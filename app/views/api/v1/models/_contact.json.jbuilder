json.additional_attributes resource.additional_attributes
json.availability_status resource.availability_status
json.email resource.email
json.id resource.id
json.name resource.name
# Dashboard only: the public and widget APIs have their own contact views.
json.whatsapp_name resource.whatsapp_name
json.internal_name resource.internal_name
json.phone_number resource.phone_number
json.blocked resource.blocked
json.identifier resource.identifier
json.company_id resource.company_id if Current.account&.feature_enabled?('companies')
json.thumbnail resource.avatar_url
json.custom_attributes resource.custom_attributes
json.last_activity_at resource.last_activity_at.to_i if resource[:last_activity_at].present?
json.created_at resource.created_at.to_i if resource[:created_at].present?
# we only want to output contact inbox when its /contacts endpoints
if defined?(with_contact_inboxes) && with_contact_inboxes.present?
  json.contact_inboxes do
    json.array! resource.contact_inboxes do |contact_inbox|
      json.partial! 'api/v1/models/contact_inbox', formats: [:json], resource: contact_inbox
    end
  end
end
# only the leads list asks for it (contacts endpoints with leads=true)
if defined?(with_crm_lead) && with_crm_lead && resource.crm_lead_mark
  json.lead_mark do
    json.partial! 'api/v1/models/crm_lead_mark', formats: [:json], lead_mark: resource.crm_lead_mark
    json.owner lead_list_details.owner(resource)&.slice(:id, :available_name)
    json.open_value_cents lead_list_details.open_value_cents(resource)
  end
end
