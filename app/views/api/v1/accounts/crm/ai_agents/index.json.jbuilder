json.payload @agents do |agent|
  json.partial! 'api/v1/accounts/crm/ai_agents/agent', agent: agent
end
json.meta do
  json.capabilities CrmAiAgent::CAPABILITIES
  json.roles CrmAiAgent::ROLES
  json.active_capabilities CrmAiAgent::ACTIVE_CAPABILITIES
  json.max_instructions CrmAiAgent::MAX_INSTRUCTIONS
  json.max_knowledge CrmAiAgent::MAX_KNOWLEDGE
end
