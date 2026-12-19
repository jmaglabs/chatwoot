json.payload @runs do |run|
  json.partial! 'api/v1/accounts/crm/followup_flows/run', run: run
  json.next_step do
    json.partial! 'api/v1/accounts/crm/followup_flows/next_step', next_step: @next_steps[run.id]
  end
end
json.flows @flows do |flow|
  json.id flow.id
  json.name flow.name
  json.trigger_type flow.trigger_type
end
