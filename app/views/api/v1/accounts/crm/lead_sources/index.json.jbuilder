json.payload @lead_sources do |lead_source|
  json.partial! 'api/v1/accounts/crm/lead_sources/lead_source', lead_source: lead_source
end
