json.contact_id @contact.id
json.lead @lead_mark&.active || false
if @lead_mark
  json.partial! 'api/v1/models/crm_lead_mark', formats: [:json], lead_mark: @lead_mark
  json.status_changed_by_name @lead_mark.status_changed_by&.available_name
  json.status_from_card @lead_mark.status_task_id.present?
  json.unmarked_at @lead_mark.unmarked_at&.iso8601
  json.unmarked_by_name @lead_mark.unmarked_by&.available_name
end
if @lead_mark && @record_details
  details = @record_details
  json.owner details.owner&.slice(:id, :available_name)
  json.card_totals details.totals
  json.cards details.cards do |card|
    json.id card.id
    json.title card.title
    json.funnel_id card.funnel_id
    json.funnel_name card.funnel.name
    json.stage_name card.stage.name
    json.stage_kind card.stage.kind
    json.value_cents card.value_cents
    json.closed_at card.closed_at&.iso8601
    json.updated_at card.updated_at.iso8601
  end
  json.history details.history do |change|
    json.id change.id
    json.field change.field
    json.from change.from_value
    json.to change.to_value
    json.reason change.reason
    json.reason_text change.reason_text
    json.changed_at change.changed_at.iso8601
    json.user_name change.user&.available_name
    json.task_title change.task&.title
  end
end
