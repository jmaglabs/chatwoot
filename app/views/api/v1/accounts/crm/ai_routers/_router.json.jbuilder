json.id router.id
json.name router.name
json.enabled router.enabled
json.provider router.provider
json.model router.model
# False: the account has no key of this provider, so every conversation goes to the fallback agent.
json.provider_ready router.model.present? && ready_providers.include?(router.provider)
json.min_confidence router.min_confidence
json.context_messages router.context_messages
json.fallback_agent_id router.fallback_agent_id
json.fallback_agent_name router.fallback_agent&.name
json.switch_message router.switch_message
json.intents router.intents do |intent|
  json.id intent.id
  json.name intent.name
  json.agent_id intent.crm_ai_agent_id
  json.agent_name intent.crm_ai_agent.name
  json.agent_enabled intent.crm_ai_agent.enabled
  json.description intent.description
  json.examples intent.examples
  stage = intent.destination_stage
  json.stage_id stage&.id
  json.stage_name stage && "#{stage.funnel.name} › #{stage.name}"
end
json.inboxes router.inboxes.sort_by(&:id) do |inbox|
  json.id inbox.id
  json.name inbox.name
  json.channel_type inbox.channel_type
end
json.updated_at router.updated_at&.iso8601
