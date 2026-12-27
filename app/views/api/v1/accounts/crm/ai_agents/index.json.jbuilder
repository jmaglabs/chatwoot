readiness = Crm::Ai::Readiness.new(Current.account)
json.payload @agents do |agent|
  json.partial! 'api/v1/accounts/crm/ai_agents/agent', agent: agent, readiness: readiness
end
json.meta do
  json.capabilities CrmAiAgent::CAPABILITIES
  json.active_capabilities CrmAiAgent::ACTIVE_CAPABILITIES
  json.max_instructions CrmAiAgent::MAX_INSTRUCTIONS
  json.knowledge_scopes CrmAiAgent::KNOWLEDGE_SCOPES
  # The schedules are read in this time zone.
  json.time_zone Crm::AiAgents::Schedule.time_zone(Current.account).tzinfo.name
end
