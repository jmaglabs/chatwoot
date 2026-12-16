json.id agent.id
json.name agent.name
json.enabled agent.enabled
json.instructions agent.instructions
json.knowledge agent.knowledge
json.capabilities agent.capabilities
json.handoff_team_id agent.handoff_team_id
json.handoff_team_name agent.handoff_team&.name
json.handoff_assignee_id agent.handoff_assignee_id
json.handoff_assignee_name agent.handoff_assignee&.name
json.handoff_message agent.handoff_message
json.max_replies_per_conversation agent.max_replies_per_conversation
json.agent_bot_id agent.agent_bot_id
json.inboxes agent.inboxes.sort_by(&:id) do |inbox|
  json.id inbox.id
  json.name inbox.name
  json.channel_type inbox.channel_type
end
json.inbox_ids agent.inboxes.map(&:id).sort
json.created_at agent.created_at&.iso8601
json.updated_at agent.updated_at&.iso8601
