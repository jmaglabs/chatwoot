# The contacts of a list, from its tab, search, labels, saved filter and situation,
# all together. The pages and "select everything in this filter" use the same one,
# so the total on screen and the selected items always match.
class ContactListFinder
  SEARCH_SQL = <<~SQL.squish.freeze
    contacts.name ILIKE :search OR contacts.email ILIKE :search OR
    contacts.phone_number ILIKE :search OR contacts.identifier LIKE :search OR
    contacts.phone_number IN (:phones)
  SQL

  def initialize(account, user, params)
    @account = account
    @user = user
    @params = params
  end

  def perform
    contacts = @params[:payload].present? ? filtered_contacts : base_contacts
    contacts = contacts.tagged_with(@params[:labels], any: true) if @params[:labels].present?
    contacts = contacts.where(SEARCH_SQL, search: "%#{search}%", phones: searched_phones) if search.present?
    contacts = contacts.in_situation(situation, online_ids: online_ids) if situation.present?
    contacts = contacts.where(id: CrmContactAiBlock.where(account_id: @account.id).select(:contact_id)) if ai_blocked?
    contacts
  end

  private

  def filtered_contacts
    Contacts::FilterService.new(@account, @user, @params, base_relation: base_contacts).perform(count: false)[:contacts]
  end

  # The search, "online now" and "IA bloqueada" also reach visitors without e-mail, phone or identifier.
  def base_contacts
    return @account.contacts.marked_as_lead if leads?
    return @account.contacts if search.present? || situation == 'online' || ai_blocked?

    @account.contacts.resolved_contacts(use_crm_v2: @account.feature_enabled?('crm_v2'))
  end

  def leads?
    ActiveModel::Type::Boolean.new.cast(@params[:leads])
  end

  # Only the contacts the AI never answers (CrmContactAiBlock).
  def ai_blocked?
    ActiveModel::Type::Boolean.new.cast(@params[:ai_blocked])
  end

  def search
    @search ||= @params[:q].to_s.strip
  end

  # A Brazilian phone finds the contact with and without the ninth digit.
  def searched_phones
    Contacts::PhoneLookupService.new(account: @account, phone_number: search).phone_numbers
  end

  def situation
    @params[:situation].to_s
  end

  def online_ids
    OnlineStatusTracker.get_available_contact_ids(@account.id)
  end
end
