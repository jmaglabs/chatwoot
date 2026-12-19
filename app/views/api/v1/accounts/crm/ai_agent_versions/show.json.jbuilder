json.payload do
  json.partial! 'api/v1/accounts/crm/ai_agent_versions/version', version: @version
  json.config Crm::AiAgents::Config::WHOLE_BASE.merge(@version.config)
end
