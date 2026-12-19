json.id agent.id
json.name agent.name
json.role agent.role
json.enabled agent.enabled
json.provider agent.provider
json.model agent.model
# False: the account has no key of this provider, so the agent does not answer.
json.provider_ready agent.model.present? && ready_providers.include?(agent.provider)
json.routing_description agent.routing_description
json.instructions agent.instructions
json.knowledge_scope agent.knowledge_scope
json.knowledge_item_ids agent.knowledge_item_ids
json.knowledge_file_ids agent.knowledge_file_ids
json.capabilities agent.capabilities
json.handoff_team_id agent.handoff_team_id
json.handoff_team_name agent.handoff_team&.name
json.handoff_assignee_id agent.handoff_assignee_id
json.handoff_assignee_name agent.handoff_assignee&.name
json.handoff_message agent.handoff_message
json.hear_audio agent.hear_audio
json.see_images agent.see_images
json.max_replies_per_conversation agent.max_replies_per_conversation
json.agent_bot_id agent.agent_bot_id
json.inboxes agent.inboxes.sort_by(&:id) do |inbox|
  json.id inbox.id
  json.name inbox.name
  json.channel_type inbox.channel_type
end
json.inbox_ids agent.inboxes.map(&:id).sort
json.routes agent.route_targets.sort_by(&:id) do |target|
  json.id target.id
  json.name target.name
end
json.route_agent_ids agent.route_targets.map(&:id).sort
json.created_at agent.created_at&.iso8601
json.updated_at agent.updated_at&.iso8601
# The fields above are the published configuration; a draft waits until somebody publishes it.
json.published_version agent.published_version
json.has_draft agent.draft.present?
json.draft_by_mcp agent.draft_mcp_access&.name
