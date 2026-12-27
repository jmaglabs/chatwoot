readiness = Crm::Ai::Readiness.new(Current.account)
json.payload do
  json.partial! 'api/v1/accounts/crm/ai_agents/agent', agent: @agent, readiness: readiness
  if @agent.draft.present?
    json.draft do
      json.config Crm::AiAgents::Config.without_gone(@agent, @agent.draft)
      json.saved_at @agent.draft_saved_at&.iso8601
      json.saved_by @agent.draft_saved_by&.name
      # The external AI that saved it, through MCP.
      json.saved_by_mcp @agent.draft_mcp_access&.name
      # The published version changed after this draft was started.
      json.outdated @agent.draft_base_version != @agent.published_version
    end
  end
end
