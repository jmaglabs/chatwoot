json.payload @runs do |run|
  json.partial! 'api/v1/accounts/crm/followup_flows/run', run: run
end
json.flows @flows do |flow|
  json.id flow.id
  json.name flow.name
  json.trigger_type flow.trigger_type
end
