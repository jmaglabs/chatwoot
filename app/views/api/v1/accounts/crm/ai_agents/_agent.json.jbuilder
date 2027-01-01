json.id agent.id
json.name agent.name
json.enabled agent.enabled
json.provider agent.provider
json.model agent.model
# False: the account has no key of this provider, so the agent does not answer.
json.provider_ready readiness.ready?(agent)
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
json.read_pdfs agent.read_pdfs
json.see_videos agent.see_videos
# Seven days, Sunday first, each { start, end } or null; null for always.
# A closed day is {}: Rails drops null from the arrays of a request.
json.schedule(agent.schedule&.map { |day| day || {} })
json.closed_on_holidays agent.closed_on_holidays
json.out_of_hours_message agent.out_of_hours_message
json.time_zone agent.hours.zone.tzinfo.name
json.filters agent.filters.presence || {}
# Tools of other systems: [{ tool_id, mode }] (Agente de IA > Ferramentas).
json.tool_choices agent.tool_choices
# Some of them may change something in the other system.
json.acts_on_other_systems agent.acts_on_other_systems?
# Pode pesquisar na web: account (default of Configurações da IA), on or off; provider null = the main one of the account.
json.web_search agent.web_search
json.web_search_provider agent.web_search_provider
# Respostas em áudio: off, when_audio or always; voice_speed null = normal (Crm::Ai::Voice).
json.voice_reply agent.voice_reply
json.voice_provider agent.voice_provider
json.voice_id agent.voice_id
json.voice_speed agent.voice_speed&.to_f
# Imagens e vídeos: off, images or images_and_videos, with the OpenRouter models (Crm::Ai::MediaCreation).
json.media_creation agent.media_creation
json.image_model agent.image_model
json.video_model agent.video_model
json.agent_bot_id agent.agent_bot_id
json.inboxes agent.inboxes.sort_by(&:id) do |inbox|
  json.id inbox.id
  json.name inbox.name
  json.channel_type inbox.channel_type
end
json.inbox_ids agent.inboxes.map(&:id).sort
json.routers agent.routers do |router|
  json.id router.id
  json.name router.name
end
json.routes agent.route_targets.sort_by(&:id) do |target|
  json.id target.id
  json.name target.name
end
json.route_agent_ids agent.route_targets.map(&:id).sort
# Colleagues it may ask a question while it answers (Crm::AiAgents::Consultation).
json.consult_agent_ids agent.consult_agent_ids
# Before changing something in another system: 'ask' the team or 'auto'.
json.action_autonomy agent.action_autonomy
json.created_at agent.created_at&.iso8601
json.updated_at agent.updated_at&.iso8601
# The fields above are the published configuration; a draft waits until somebody publishes it.
json.published_version agent.published_version
json.has_draft agent.draft.present?
json.draft_by_mcp agent.draft_mcp_access&.name
