class ContactMergeAction
  include Events::Types
  # joined_by: :person (someone of the team), :verified_identity (the same identifier, proven) or :typed_details (an
  # email or phone nobody proved).
  pattr_initialize [:account!, :base_contact!, :mergee_contact!, { joined_by: :person }]

  def perform
    # This case happens when an agent updates a contact email in dashboard,
    # while the contact also update his email via email collect box
    return @base_contact if base_contact.id == mergee_contact.id

    ActiveRecord::Base.transaction do
      validate_contacts
      merge_conversations
      merge_messages
      merge_contact_inboxes
      merge_contact_notes
      merge_crm_contact_memories
      merge_calls
      merge_blacklist
      merge_crm_opt_out
      merge_crm_ai_block
      merge_whatsapp_marketing_preferences
      merge_crm_lead_mark
      merge_crm_ads_and_deals
      merge_and_remove_mergee_contact
    end
    @base_contact
  end

  private

  def validate_contacts
    return if belongs_to_account?(@base_contact) && belongs_to_account?(@mergee_contact)

    raise StandardError, 'contact does not belong to the account'
  end

  def belongs_to_account?(contact)
    @account.id == contact.account_id
  end

  def merge_conversations
    Conversation.where(contact_id: @mergee_contact.id).update(contact_id: @base_contact.id)
  end

  def merge_contact_notes
    Note.where(contact_id: @mergee_contact.id, account_id: @mergee_contact.account_id).update(contact_id: @base_contact.id)
  end

  # What is known about the customer follows the kept contact. What the AI wrote alone does only when a person says
  # both are the same: a visitor could tell it anything and then type the email of someone else.
  def merge_crm_contact_memories
    CrmContactMemory.merge!(base: @base_contact, mergee: @mergee_contact, with_ai: joined_by == :person)
  end

  def merge_messages
    Message.where(sender: @mergee_contact).update(sender: @base_contact)
  end

  def merge_contact_inboxes
    ContactInbox.where(contact_id: @mergee_contact.id).update(contact_id: @base_contact.id)
  end

  def merge_calls
    # overridden in enterprise/app/actions/enterprise/contact_merge_action.rb
  end

  # The merged contact receives nothing when either one was in the blacklist.
  def merge_blacklist
    ContactBlacklist.merge!(base: @base_contact, mergee: @mergee_contact)
  end

  # A customer who asked to stop automated messages keeps that choice after a merge.
  def merge_crm_opt_out
    return if CrmContactOptOut.opted_out?(@base_contact)

    CrmContactOptOut.where(contact_id: @mergee_contact.id).update(contact_id: @base_contact.id)
  end

  # The AI keeps away from the merged contact when it was blocked for either one.
  def merge_crm_ai_block
    return if CrmContactAiBlock.blocked?(@base_contact)

    CrmContactAiBlock.where(contact_id: @mergee_contact.id).update(contact_id: @base_contact.id)
  end

  # Same for what the customer chose on WhatsApp about marketing messages.
  def merge_whatsapp_marketing_preferences
    WhatsappMarketingPreference.merge!(from: @mergee_contact, into: @base_contact)
  end

  # The base contact keeps its own mark (or its "not a lead" choice), and the
  # history of both leads stays together.
  def merge_crm_lead_mark
    CrmLeadChange.where(contact_id: @mergee_contact.id).update(contact_id: @base_contact.id)
    base_mark = CrmLeadMark.find_by(contact_id: @base_contact.id)
    mergee_mark = CrmLeadMark.find_by(contact_id: @mergee_contact.id)
    return if mergee_mark.nil?

    base_mark ? base_mark.absorb!(mergee_mark) : mergee_mark.update!(contact_id: @base_contact.id)
  end

  # The ads report links a sale to the ad its contact clicked, so both follow
  # the contact instead of losing it.
  def merge_crm_ads_and_deals
    CrmAdClick.where(contact_id: @mergee_contact.id).update(contact_id: @base_contact.id)
    CrmTask.where(contact_id: @mergee_contact.id).update(contact_id: @base_contact.id)
  end

  def merge_and_remove_mergee_contact
    mergable_attribute_keys = %w[identifier name email phone_number additional_attributes custom_attributes]
    base_contact_attributes = base_contact.attributes.slice(*mergable_attribute_keys).compact_blank
    mergee_contact_attributes = mergee_contact.attributes.slice(*mergable_attribute_keys).compact_blank

    # attributes in base contact are given preference
    merged_attributes = mergee_contact_attributes.deep_merge(base_contact_attributes)
    merged_attributes['contact_type'] = higher_contact_type
    merged_attributes['typed_link_at'] = typed_link_at

    @mergee_contact.reload.leaves_by('merge').destroy!
    Rails.configuration.dispatcher.dispatch(CONTACT_MERGED, Time.zone.now, contact: @base_contact)
    @base_contact.update!(merged_attributes)
  end

  # See Crm::Ai::PersonProof.
  def typed_link_at
    return Crm::Ai::PersonProof::ALWAYS if joined_by == :typed_details

    [base_contact, mergee_contact].filter_map(&:typed_link_at).min
  end

  def higher_contact_type
    [base_contact, mergee_contact].map(&:contact_type).max_by { |type| Contact.contact_types[type] }
  end
end
