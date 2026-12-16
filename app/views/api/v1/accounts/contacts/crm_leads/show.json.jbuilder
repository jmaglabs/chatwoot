json.contact_id @contact.id
json.lead @lead_mark&.active || false
if @lead_mark
  json.partial! 'api/v1/models/crm_lead_mark', formats: [:json], lead_mark: @lead_mark
  json.unmarked_at @lead_mark.unmarked_at&.iso8601
  json.unmarked_by_name @lead_mark.unmarked_by&.available_name
end
