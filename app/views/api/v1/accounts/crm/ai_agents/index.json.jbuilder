ready_providers = Crm::Ai::AccountProvider.ready_providers(Current.account)
json.payload @agents do |agent|
  json.partial! 'api/v1/accounts/crm/ai_agents/agent', agent: agent, ready_providers: ready_providers
end
json.meta do
  json.capabilities CrmAiAgent::CAPABILITIES
  json.roles CrmAiAgent::ROLES
  json.active_capabilities CrmAiAgent::ACTIVE_CAPABILITIES
  json.max_instructions CrmAiAgent::MAX_INSTRUCTIONS
  json.knowledge_scopes CrmAiAgent::KNOWLEDGE_SCOPES
end
