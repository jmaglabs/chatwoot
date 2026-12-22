# Writes what the Qualificador found on each lead: the score, segment, summary
# and reason in additional_attributes['qualifier'] of the contact, and the
# temperature in Leads CRM (CrmLeadMark#change_temperature!, reason
# ai_qualifier). A temperature a person chose is kept: only an empty one or one
# set by the system changes. Sends nothing.
#
#   Crm::AiTeam::Qualifier::Save.new(account).save(leads)
#   # => { 'qualified' => 8, 'contact_ids' => [...] }
class Crm::AiTeam::Qualifier::Save
  REASON = 'ai_qualifier'.freeze
  FIELDS = %w[score temperature segment summary reason].freeze

  def initialize(account)
    @account = account
  end

  def save(leads)
    ids = []
    Array(leads).first(Crm::AiTeam::Qualifier::Request::MAX_COUNT).each do |lead|
      lead = lead.to_h.stringify_keys
      contact = @account.contacts.find_by(id: lead['contact_id'])
      next if contact.nil? || !lead['score'].is_a?(Integer)

      write(contact, lead)
      ids << contact.id
    rescue ActiveRecord::RecordInvalid
      next
    end
    { 'qualified' => ids.size, 'contact_ids' => ids }
  end

  # Leads qualified since this time (the limits of the agent).
  def self.count_since(account, time)
    Contact.where(account_id: account.id)
           .where("contacts.additional_attributes -> 'qualifier' ->> 'qualified_at' >= ?", time.utc.iso8601).count
  end

  private

  def write(contact, lead)
    attributes = contact.additional_attributes.to_h
    kept = attributes['qualifier'].to_h.slice('first_contact_at', 'first_contact_template')
    attributes['qualifier'] = kept.merge(lead.slice(*FIELDS)).merge('qualified_at' => Time.current.utc.iso8601)
    contact.update!(additional_attributes: attributes)
    warm_up(contact, lead['temperature'])
  end

  def warm_up(contact, temperature)
    mark = CrmLeadMark.find_by(contact_id: contact.id)
    return unless mark&.active && CrmLeadMark::TEMPERATURES.include?(temperature)
    return unless mark.temperature.nil? || mark.temperature_auto

    mark.change_temperature!(temperature, reason: REASON)
  end
end
