# The contacts of a list, from its tab, search, labels, saved filter and situation
# (and the status and temperature, on the leads page), all together. The pages and
# "select everything in this filter" use the same one, so the total on screen and
# the selected items always match.
class ContactListFinder
  # The three names of a contact: the person's, the WhatsApp profile's and the team's.
  NAMES_SQL = 'contacts.name ILIKE :search OR contacts.whatsapp_name ILIKE :search OR contacts.internal_name ILIKE :search'.freeze
  SEARCH_SQL = <<~SQL.squish.freeze
    #{NAMES_SQL} OR contacts.email ILIKE :search OR
    contacts.phone_number ILIKE :search OR contacts.identifier LIKE :search OR
    contacts.phone_number IN (:phones)
  SQL
  LEAD_STATUSES = (CrmLeadMark::STATUSES + ['open']).freeze
  LEAD_TEMPERATURES = (CrmLeadMark::TEMPERATURES + ['none']).freeze
  LEAD_NEXT_STEPS = %w[overdue scheduled none].freeze

  def initialize(account, user, params)
    @account = account
    @user = user
    @params = params
  end

  def perform
    contacts = matching_contacts
    return contacts unless leads? && [lead_status, lead_temperature, lead_origin, lead_next_step].any?(&:present?)

    contacts.where(id: lead_marks.select(:contact_id))
  end

  # Totals for the tabs of the leads page: the same search, origin and next step,
  # whatever the status and temperature chosen. A temperature counts only the
  # open leads; `overdue` counts the open leads whose next step date has passed.
  def lead_counts
    marks = by_origin(CrmLeadMark.active.where(contact_id: matching_contacts.reorder(nil).select(Contact.arel_table[:id])))
    rows = by_next_step(marks).group(:status, :temperature).count
    open_rows = rows.select { |(status, _), _| CrmLeadMark::OPEN_STATUSES.include?(status) }
    by_temperature = CrmLeadMark::TEMPERATURES.index_with { |name| open_rows.sum { |(_, temperature), count| temperature == name ? count : 0 } }
    { open: open_rows.values.sum, **by_temperature.symbolize_keys, customer: total_of(rows, 'customer'), lost: total_of(rows, 'lost'),
      overdue: marks.next_step_overdue.count }
  end

  private

  def total_of(rows, status)
    rows.sum { |(row_status, _), count| row_status == status ? count : 0 }
  end

  def lead_status
    checked(:lead_status, LEAD_STATUSES)
  end

  def lead_temperature
    checked(:lead_temperature, LEAD_TEMPERATURES)
  end

  def lead_origin
    checked(:lead_origin, CrmLeadMark::ORIGINS)
  end

  def lead_next_step
    checked(:lead_next_step, LEAD_NEXT_STEPS)
  end

  def checked(key, allowed)
    value = @params[key].to_s
    raise ActivitySituation::UnknownSituation, "Unknown #{key}: #{value}" unless value.empty? || allowed.include?(value)

    value
  end

  def lead_marks
    marks = CrmLeadMark.active
    marks = marks.where(status: lead_status == 'open' ? CrmLeadMark::OPEN_STATUSES : lead_status) if lead_status.present?
    marks = marks.where(temperature: lead_temperature == 'none' ? nil : lead_temperature) if lead_temperature.present?
    by_next_step(by_origin(marks))
  end

  def by_origin(marks)
    lead_origin.present? ? marks.where(origin: lead_origin) : marks
  end

  # A next step "overdue" or "scheduled" is about the open leads (a customer or
  # a lost lead has nothing left to do); "none" is any lead without a date.
  def by_next_step(marks)
    case lead_next_step
    when 'overdue' then marks.next_step_overdue
    when 'scheduled' then marks.open_leads.where(next_step_at: Time.current..)
    when 'none' then marks.where(next_step_at: nil)
    else marks
    end
  end

  def matching_contacts
    contacts = @params[:payload].present? ? filtered_contacts : base_contacts
    contacts = contacts.tagged_with(@params[:labels], any: true) if @params[:labels].present?
    contacts = contacts.where(SEARCH_SQL, search: "%#{search}%", phones: searched_phones) if search.present?
    contacts = contacts.in_situation(situation, online_ids: online_ids) if situation.present?
    contacts = contacts.where(id: CrmContactAiBlock.where(account_id: @account.id).select(:contact_id)) if ai_blocked?
    contacts
  end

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
