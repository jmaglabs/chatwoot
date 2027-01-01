# What a configuration (Crm::AiAgents::Config) still points to: the teams, people, agents,
# labels, funnels, articles, files and tools that no longer exist are left out.
module Crm::AiAgents::ConfigReferences
  def self.of(agent, config)
    account_id = agent.account_id
    {
      'handoff_team_id' => Team.where(account_id: account_id, id: config['handoff_team_id']).pick(:id),
      'handoff_assignee_id' => AccountUser.where(account_id: account_id, user_id: config['handoff_assignee_id']).pick(:user_id),
      Crm::AiAgents::Config::ROUTES => other_agents(agent, config[Crm::AiAgents::Config::ROUTES]),
      'consult_agent_ids' => other_agents(agent, config['consult_agent_ids']),
      'capabilities' => Array(config['capabilities']) & CrmAiAgent::CAPABILITIES,
      'filters' => filter_references(agent, config['filters'])
    }.merge(knowledge_references(agent, config), 'tool_choices' => CrmAiAgent.existing_tool_choices(account_id, config['tool_choices']))
  end

  def self.other_agents(agent, ids)
    CrmAiAgent.where(account_id: agent.account_id, id: ids).where.not(id: agent.id).order(:id).ids
  end

  def self.knowledge_references(agent, config)
    {
      'knowledge_item_ids' => CrmKnowledgeItem.offered_to(agent).where(id: config['knowledge_item_ids']).order(:id).ids,
      'knowledge_file_ids' => CrmKnowledgeFile.offered_to(agent).where(id: config['knowledge_file_ids']).order(:id).ids
    }
  end

  # The filters without the labels and funnels that no longer exist.
  def self.filter_references(agent, filters)
    filters = Crm::AiAgents::EntryFilter.normalize(filters)
    labels = Label.where(account_id: agent.account_id).pluck(:title).map(&:downcase)
    funnels = CrmFunnel.where(account_id: agent.account_id).ids
    known = { 'labels' => labels, 'funnel_ids' => funnels }
    kept = filters.filter_map do |key, items|
      allowed = known.find { |kind, _| key.end_with?(kind) }&.last
      items &= allowed if allowed
      [key, items] if items.any?
    end
    kept.to_h
  end

  private_class_method :other_agents, :knowledge_references, :filter_references
end
