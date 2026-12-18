ready_providers = Crm::Ai::AccountProvider.ready_providers(Current.account)
json.payload do
  json.partial! 'api/v1/accounts/crm/ai_agents/agent', agent: @agent, ready_providers: ready_providers
end
