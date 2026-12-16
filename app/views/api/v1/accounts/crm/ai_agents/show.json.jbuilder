json.payload do
  json.partial! 'api/v1/accounts/crm/ai_agents/agent', agent: @agent
end
