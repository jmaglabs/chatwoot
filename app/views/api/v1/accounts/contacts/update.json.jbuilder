json.payload do
  json.partial! 'api/v1/models/contact_listing', formats: [:json], resource: @contact, with_contact_inboxes: @include_contact_inboxes
end
