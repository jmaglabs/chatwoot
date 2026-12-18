ai_provider = Crm::Ai::AccountProvider.new(CrmAiSetting.for(Current.account))
json.payload do
  json.partial! 'api/v1/accounts/crm/ai_agents/agent', agent: @agent, ai_provider: ai_provider
  if @agent.draft.present?
    json.draft do
      json.config Crm::AiAgents::Config.still_valid(@agent, @agent.draft).first
      json.saved_at @agent.draft_saved_at&.iso8601
      json.saved_by @agent.draft_saved_by&.name
      # The published version changed after this draft was started.
      json.outdated @agent.draft_base_version != @agent.published_version
    end
  end
end
