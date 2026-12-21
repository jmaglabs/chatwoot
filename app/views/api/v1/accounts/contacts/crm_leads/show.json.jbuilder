json.contact_id @contact.id
json.lead @lead_mark&.active || false
if @lead_mark
  json.partial! 'api/v1/models/crm_lead_mark', formats: [:json], lead_mark: @lead_mark
  json.status_changed_by_name @lead_mark.status_changed_by&.available_name
  json.status_from_card @lead_mark.status_task_id.present?
  json.unmarked_at @lead_mark.unmarked_at&.iso8601
  json.unmarked_by_name @lead_mark.unmarked_by&.available_name
end
