json.payload @runs do |run|
  json.partial! 'api/v1/accounts/crm/followup_flows/run', run: run
  json.next_step do
    json.partial! 'api/v1/accounts/crm/followup_flows/next_step', next_step: @next_steps[run.id]
  end
  json.conversation do
    json.id run.conversation.id
    json.display_id run.conversation.display_id
    json.contact_name run.conversation.contact&.name
    json.inbox_name run.conversation.inbox&.name
  end
end
json.flows @flows do |flow|
  json.id flow.id
  json.name flow.name
end
json.meta do
  json.count @runs.total_count
  json.current_page @runs.current_page
  json.per_page Crm::Followups::Queue::PER_PAGE
end
