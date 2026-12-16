json.payload @events do |event|
  json.partial! 'api/v1/accounts/crm/lead_sources/event', event: event
end
