# Tools of Mcp::AiAgents::Tools for the AI agents: read, draft, test, publish and history.
module Mcp::AiAgents::AgentTools
  # An AI in a loop must not fill the account with agents.
  MAX_AGENTS = 100
  # Each test is a paid call; the monthly limit of the account still applies.
  TESTS_PER_HOUR = 30

  private

  def agents
    CrmAiAgent.where(account_id: @account.id)
  end

  def agent
    @agent ||= begin
      found = agents.find_by(id: @args['agent_id'])
      raise Mcp::Tools::Error, 'AI agent not found in this account. See list_ai_agents.' if found.nil?

      touched(found)
    end
  end

  def touched(agent)
    @target = { agent_id: agent.id, agent_name: agent.name }
    agent
  end

  def versions(agent)
    Crm::AiAgents::Versions.new(agent, mcp_access: @access)
  end

  # Every read starts from the database: what was loaded before a change is old.
  def present(id)
    Mcp::AiAgents::Presenter.agent(agents.find(id))
  end

  def config_arguments
    chosen = @args.values_at('knowledge_item_ids', 'knowledge_file_ids').any?(&:present?)
    if chosen && @args['knowledge_scope'] != 'selected'
      raise Mcp::Tools::Error, 'Send knowledge_scope "selected" together with the articles or files: with "all" the agent reads the whole base.'
    end

    @args.slice(*Mcp::AiAgents::ToolFields::CONFIG.keys.map(&:to_s))
  end

  def tool_list_ai_agents
    list = agents.includes(:inboxes, :draft_saved_by, :draft_mcp_access).order(:name, :id)
    { agents: list.map { |item| Mcp::AiAgents::Presenter.agent_summary(item) } }
  end

  def tool_get_ai_agent
    present(agent.id)
  end

  def tool_create_ai_agent
    raise Mcp::Tools::Error, "This account already has #{MAX_AGENTS} AI agents." if agents.count >= MAX_AGENTS

    created = CrmAiAgent.new(account: @account, enabled: false)
    CrmAiAgent.transaction do
      Crm::AiAgents::Config.apply!(created, config_arguments)
      versions(created).record('created')
    end
    touched(created)
    present(created.id).merge(note: 'Created turned off and without inboxes. An administrator does both in Chatwoot.')
  end

  def tool_save_ai_agent_draft
    raise Mcp::Tools::Error, 'Send at least one field of the configuration to change.' if config_arguments.empty?

    versions(agent).change_draft!(config_arguments, revision: @args['revision'])
    present(agent.id)
  rescue Crm::AiAgents::Versions::Outdated
    outdated!('agent')
  end

  def tool_publish_ai_agent_draft
    raise Mcp::Tools::Error, 'This agent has no draft to publish.' if agent.draft.blank?

    versions(agent).publish_draft!(revision: @args['revision'])
    @target[:version] = agent.reload.published_version
    present(agent.id)
  rescue Crm::AiAgents::Versions::Outdated => e
    outdated!('agent') if e.message == 'revision'
    raise Mcp::Tools::Error, 'Somebody published another configuration after this draft was started, and publishing the draft would undo ' \
                             'it. An administrator has to compare and publish it in Chatwoot.'
  end

  def tool_test_ai_agent_draft
    config = agent.draft.present? ? Crm::AiAgents::Config.without_gone(agent, agent.draft) : {}
    messages = @args['messages'].map(&:symbolize_keys)
    test = Crm::AiAgents::TestRun.new(agent: agent, messages: messages, config: config)
    raise Mcp::Tools::Error, "This access can test #{TESTS_PER_HOUR} times an hour. Wait before you test again." if too_many_tests?

    Mcp::AiAgents::Presenter.test(test.perform).merge(tested: agent.draft.present? ? 'draft' : 'published')
  rescue Crm::AiAgents::TestRun::InvalidConversation
    raise Mcp::Tools::Error, 'The last message must be from the customer (role user) and cannot be blank.'
  end

  def too_many_tests?
    Redis::RateLimit.new("MCP_AI_ACCESS_TESTS::#{@access.id}", limit: TESTS_PER_HOUR, window: 1.hour).exceeded?
  end

  def tool_list_ai_agent_versions
    rows = agent.versions.includes(:user, :mcp_access).newest_first.to_a
    list = rows.each_with_index.map do |version, index|
      Mcp::AiAgents::Presenter.version(version).merge(current: version.number == agent.published_version,
                                                      changed_fields: rows[index + 1] ? version.changes_from(rows[index + 1]) : [])
    end
    { agent_id: agent.id, versions: list }
  end

  def tool_get_ai_agent_version
    version = agent.versions.find_by(number: @args['number'])
    raise Mcp::Tools::Error, 'Version not found. See list_ai_agent_versions.' if version.nil?

    Mcp::AiAgents::Presenter.version(version).merge(agent_id: agent.id, config: version.config)
  end
end
