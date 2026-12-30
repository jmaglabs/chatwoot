# retain_original_contact_name: false / true
# In case of setUser we want to update the name of the identified contact,
# which is the default behaviour
#
# But, In case of contact merge during prechat form contact update.
# We don't want to update the name of the identified original contact.

class ContactIdentifyAction
  include UrlHelper
  # contact_inbox is the session that sent the request. Its inbox decides whether details alone can merge contacts.
  # identity_proven: this request proved its identifier (HMAC). What the session proved before may be another one.
  pattr_initialize [:contact!, :params!, :contact_inbox!,
                    { retain_original_contact_name: false, discard_invalid_attrs: false, identity_proven: false }]

  def perform
    @attributes_to_update = [:identifier, :name, :email, :phone_number]

    ActiveRecord::Base.transaction do
      forget_previous_identity
      merge_if_existing_identified_contact
      merge_if_existing_email_contact
      merge_if_existing_phone_number_contact
      update_contact
    end
    @contact
  end

  private

  def account
    @account ||= @contact.account
  end

  # The verified sessions proved the identifier the contact had, not the new one.
  def forget_previous_identity
    return if params[:identifier].blank? || @contact.identifier == params[:identifier].to_s

    contact_inbox.update!(hmac_verified: false) if contact_inbox.hmac_verified? && !identity_proven
    @contact.contact_inboxes.where(hmac_verified: true).where.not(id: contact_inbox.id).find_each { |session| session.update!(hmac_verified: false) }
    Crm::Ai::PersonProof.typed_join(@contact) if @contact.identifier.present?
  end

  def merge_if_existing_identified_contact
    return unless merge_contacts?(existing_identified_contact, :identifier)

    process_contact_merge(existing_identified_contact, joined_by: verified_identity? ? :verified_identity : :typed_details)
  end

  def merge_if_existing_email_contact
    return unless merge_contacts?(existing_email_contact, :email)

    process_contact_merge(existing_email_contact)
  end

  def merge_if_existing_phone_number_contact
    return unless merge_contacts?(existing_phone_number_contact, :phone_number)
    return unless mergable_phone_contact?

    process_contact_merge(existing_phone_number_contact)
  end

  # The request proved the identifier and brings nothing but its own session, to a contact nobody else only said to be.
  def verified_identity?
    return false unless identity_proven && @contact.identifier.blank? && @contact.contact_inboxes.where.not(id: contact_inbox.id).none?

    existing_identified_contact.contact_inboxes.where(hmac_verified: false).joins(:inbox)
                               .where(inboxes: { channel_type: Crm::Ai::PersonProof::TYPED_CHANNELS }).none?
  end

  def process_contact_merge(mergee_contact, joined_by: :typed_details)
    @contact = merge_contact(mergee_contact, @contact, joined_by)
    @attributes_to_update.delete(:name) if retain_original_contact_name
  end

  def existing_identified_contact
    return if params[:identifier].blank?

    @existing_identified_contact ||= account.contacts.find_by(identifier: params[:identifier])
  end

  def existing_email_contact
    return if params[:email].blank?

    @existing_email_contact ||= account.contacts.from_email(params[:email])
  end

  def existing_phone_number_contact
    return if params[:phone_number].blank?

    @existing_phone_number_contact ||= account.contacts.find_by(phone_number: params[:phone_number])
  end

  # On the site chat an identifier alone, without proof, does not reach a contact known from elsewhere:
  # by a verified session, by any way of talking other than the site chat, or by no session at all
  # (imported, or created by the team or through the API).
  def claim_without_proof?
    return @claim_without_proof if defined?(@claim_without_proof)

    @claim_without_proof = !identity_proven && contact_inbox.inbox.web_widget? && known_elsewhere?(existing_identified_contact)
  end

  def known_elsewhere?(owner)
    return false if owner.blank? || owner.id == @contact.id

    sessions = owner.contact_inboxes.includes(:inbox).to_a
    sessions.empty? || sessions.any? { |session| session.hmac_verified? || !session.inbox.web_widget? }
  end

  def reserved?(existing_contact)
    claim_without_proof? && existing_contact.id == existing_identified_contact.id
  end

  def merge_contacts?(existing_contact, key)
    return if existing_contact.blank?

    return leave_out(key) if reserved?(existing_contact)

    return true if params[:identifier].blank? && anonymous_widget_visitor_on_open_inbox?

    # we want to prevent merging contacts with different identifiers
    return leave_out(key) if existing_contact.identifier.present? && existing_contact.identifier != params[:identifier]

    true
  end

  # The attribute stays with the other contact, so it is not written on this one.
  def leave_out(key)
    @attributes_to_update.delete(key)
    false
  end

  # An anonymous widget visitor can join an identified contact by entering its email or phone number.
  # A contact that already has an identifier never joins a different one, and inboxes that require
  # identity validation keep visitors apart until they pass it. A verified session never joins this way,
  # because it would carry its verified flag to the matched contact. Client API responses return the
  # contact's details to the session, so API inboxes never join an identified contact this way.
  def anonymous_widget_visitor_on_open_inbox?
    return false if contact_inbox.hmac_verified?

    @contact.identifier.blank? && contact_inbox.inbox.web_widget? && !contact_inbox.inbox.channel.hmac_mandatory
  end

  # case: contact 1: email: 1@test.com, phone: 123456789
  # params: email: 2@test.com, phone: 123456789
  # we don't want to overwrite 1@test.com since email parameter takes higer priority
  def mergable_phone_contact?
    return true if params[:email].blank?

    if existing_phone_number_contact.email.present? && existing_phone_number_contact.email != params[:email]
      @attributes_to_update.delete(:phone_number)
      return false
    end
    true
  end

  def update_contact
    @contact.attributes = params.slice(*@attributes_to_update).reject do |_k, v|
      v.blank?
    end.merge({ custom_attributes: custom_attributes, additional_attributes: additional_attributes })
    # blank identifier or email will throw unique index error
    # TODO: replace reject { |_k, v| v.blank? } with compact_blank when rails is upgraded
    @contact.discard_invalid_attrs if discard_invalid_attrs
    Crm::Ai::PersonProof.typed_changes(@contact)
    @contact.save! if @contact.changed?
    enqueue_avatar_job
  end

  def enqueue_avatar_job
    return unless params[:avatar_url].present? && !@contact.avatar.attached?
    return unless url_valid?(params[:avatar_url])

    Avatar::AvatarFromUrlJob.perform_later(@contact, params[:avatar_url])
  end

  def merge_contact(base_contact, merge_contact, joined_by)
    return base_contact if base_contact.id == merge_contact.id

    Rails.logger.info "[CONTACT_IDENTIFY] Merging contact #{merge_contact.id} into contact #{base_contact.id} in account #{account.id}"
    ContactMergeAction.new(
      account: account,
      base_contact: base_contact,
      mergee_contact: merge_contact,
      joined_by: joined_by
    ).perform
  end

  def custom_attributes
    return @contact.custom_attributes if params[:custom_attributes].blank?

    (@contact.custom_attributes || {}).deep_merge(params[:custom_attributes].stringify_keys)
  end

  def additional_attributes
    return @contact.additional_attributes if params[:additional_attributes].blank?

    (@contact.additional_attributes || {}).deep_merge(params[:additional_attributes].stringify_keys)
  end
end
