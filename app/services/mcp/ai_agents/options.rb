# What can be chosen in the configuration of an AI agent of this account: ids and names only. Of a
# provider it says whether there is a key, never anything of the key.
class Mcp::AiAgents::Options
  MAX_ROWS = 200

  def initialize(account)
    @account = account
  end

  def to_h
    { account_ai: account_ai, providers: providers, capabilities: capabilities, inboxes: inboxes, routers: routers, teams: teams,
      people: people, limits: limits }
  end

  private

  # The main AI (provider: account) and the reserves that answer when an AI fails, in order.
  def account_ai
    chain = Crm::Ai::AccountChain.new(@account).providers.map { |item| { provider: item.provider, model: item.model } }
    { ready: chain.any?, main: chain.first, reserves: chain.drop(1) }
  end

  def providers
    ready = Crm::Ai::AccountProvider.ready_providers(@account)
    Crm::Ai::AccountProvider::PROVIDERS.map do |provider|
      { provider: provider, has_key: ready.include?(provider), suggested_model: Crm::Ai::AccountProvider.default_model_for(provider),
        models: models_for(provider, ready), takes_audio: Crm::Ai::ModelOptions.takes_audio?(provider) }
    end
  end

  # OpenRouter has hundreds of models in a list read from its site: listed only when the account has its key.
  def models_for(provider, ready)
    return [] if provider == Crm::Ai::AccountProvider::OPENROUTER && ready.exclude?(provider)

    Crm::Ai::Pricing.models_for(provider)
  end

  # works: false when the administrator of the platform turned that part off for the account.
  def capabilities
    CrmAiAgent::CAPABILITIES.map do |name|
      part = Crm::AiAgents::Actions::CAPABILITY_MODULES[name]
      { capability: name, always_on: name == 'handoff', works: part.nil? || AccountModules.enabled?(@account, part),
        what_it_does: Mcp::AiAgents::WritingGuide::CAPABILITIES.fetch(name) }
    end
  end

  def inboxes
    linked = CrmAiAgentInbox.joins(:crm_ai_agent).where(crm_ai_agents: { account_id: @account.id })
                            .pluck(:inbox_id, :crm_ai_agent_id).group_by(&:first)
    routed = CrmAiRouterInbox.joins(:crm_ai_router).where(crm_ai_routers: { account_id: @account.id }).pluck(:inbox_id, :crm_ai_router_id).to_h
    @account.inboxes.order(:id).limit(MAX_ROWS).map do |inbox|
      inbox.slice(:id, :name, :channel_type, :ai_reply_limit).merge(
        ai_agent_ids: routed[inbox.id] ? [] : linked.fetch(inbox.id, []).map(&:last).sort, ai_router_id: routed[inbox.id]
      )
    end
  end

  # A router sends each customer message to the agent of its subject.
  def routers
    CrmAiRouter.where(account_id: @account.id).includes(:intents).order(:id).limit(MAX_ROWS).map do |router|
      { id: router.id, name: router.name, on: router.enabled, fallback_agent_id: router.fallback_agent_id,
        subjects: router.intents.map { |intent| { name: intent.name, agent_id: intent.crm_ai_agent_id } } }
    end
  end

  def teams
    @account.teams.order(:id).limit(MAX_ROWS).map { |team| team.slice(:id, :name) }
  end

  def people
    @account.users.order(:id).limit(MAX_ROWS).map { |user| { id: user.id, name: user.name } }
  end

  def limits
    { name: 80, instructions: CrmAiAgent::MAX_INSTRUCTIONS, routing_description: CrmAiAgent::MAX_ROUTING_DESCRIPTION,
      handoff_message: CrmAiAgent::MAX_HANDOFF_MESSAGE, article_title: CrmKnowledgeItem::MAX_TITLE,
      article_content: CrmKnowledgeItem::MAX_CONTENT, articles_and_files: CrmKnowledgeItem::MAX_PER_ACCOUNT }
  end
end
