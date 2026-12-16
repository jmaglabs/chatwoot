json.payload @runs do |run|
  json.partial! 'api/v1/accounts/crm/followup_flows/run', run: run
  json.conversation do
    json.id run.conversation.id
    json.display_id run.conversation.display_id
    json.contact_name run.conversation.contact&.name
  end
  json.events run.events do |event|
    json.partial! 'api/v1/accounts/crm/followup_flows/event', event: event
  end
end
