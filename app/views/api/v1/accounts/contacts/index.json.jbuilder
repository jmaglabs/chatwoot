json.meta do
  json.count @contacts_count
  json.current_page @current_page
  json.lead_counts @lead_counts if @lead_counts
end

json.payload do
  json.array! @contacts do |contact|
    json.partial! 'api/v1/models/contact_listing', formats: [:json], resource: contact,
                                                   with_contact_inboxes: @include_contact_inboxes, with_crm_lead: @leads_view
  end
end
