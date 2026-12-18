ai_provider = Crm::Ai::AccountProvider.new(CrmAiSetting.for(Current.account))
json.payload do
  json.partial! 'api/v1/accounts/crm/ai_agents/agent', agent: @agent, ai_provider: ai_provider
end
