# Creates the leads the Prospector found: one contact of type lead for each
# company, with what Google Maps shows publicly, marked in Leads CRM with the
# origin "Serper/Prospector" and the search that found it. Sends nothing.
#
# Checked again at this moment: a phone already in the contacts (with or
# without the ninth digit) or in the Lista de bloqueio is left out.
#
#   Crm::AiTeam::Prospector::Leads.new(account, query: 'clínicas em Niterói', leads: [...]).create
#   # => { 'created' => 18, 'contact_ids' => [...], 'skipped' => { 'existing' => 2 } }
class Crm::AiTeam::Prospector::Leads
  ORIGIN = 'Serper/Prospector'.freeze
  MAX = Crm::AiTeam::Prospector::Request::MAX_COUNT

  def initialize(account, query:, leads:)
    @account = account
    @query = query.to_s
    @leads = Array(leads).first(MAX).map { |lead| lead.to_h.stringify_keys }
  end

  def create
    created = []
    skipped = Hash.new(0)
    @leads.each do |lead|
      reason = skip_reason(lead)
      next skipped[reason] += 1 if reason

      created << create_contact(lead).id
    rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
      skipped['invalid'] += 1
    end
    { 'created' => created.size, 'contact_ids' => created, 'skipped' => skipped }
  end

  private

  def skip_reason(lead)
    return 'invalid' if lead['name'].blank?

    phone = lead['phone'].presence
    return if phone.nil?
    return 'existing' if Crm::AiTeam::Prospector::Phone.existing?(@account, phone)

    'blacklist' if Crm::AiTeam::Prospector::Phone.blacklisted?(@account, phone)
  end

  def create_contact(lead)
    contact = @account.contacts.create!(
      name: lead['name'].to_s.first(120), phone_number: lead['phone'].presence, contact_type: :lead,
      additional_attributes: { 'company_name' => lead['name'].to_s.first(120), 'description' => lead['category'],
                               'website' => lead['website'], 'address' => lead['address'],
                               'prospector' => origin(lead) }.compact
    )
    CrmLeadMark.mark_by_prospector!(contact, "#{ORIGIN}: #{@query}")
    contact
  end

  # Where the lead came from (LGPD: the team can always say where the data is from).
  def origin(lead)
    { 'source' => ORIGIN, 'query' => @query, 'website' => lead['website'], 'address' => lead['address'],
      'category' => lead['category'], 'rating' => lead['rating'], 'found_at' => Time.current.iso8601 }.compact
  end
end
