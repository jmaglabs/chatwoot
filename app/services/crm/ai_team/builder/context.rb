# What the Criador de agentes may know of the account to propose an AI agent:
# the agents (names, where they answer), the inboxes, teams, articles of the
# Base de conhecimento (titles only), the providers with a key and their models.
# Never keys, webhooks, tools of other systems or customer messages.
#
# target: the agent being adjusted, when the request names one (its name in the
# question, or else in the newest message of the chat that names one) or when
# the account has only one. Its configuration (the draft, when there is one) goes
# to the AI so it can rewrite it.
class Crm::AiTeam::Builder::Context
  MAX_ARTICLES = 80
  MAX_INBOXES = 50
  MAX_TEAMS = 30
  # Fields the Criador reads and proposes (Crm::AiAgents::Config keeps the rest as it is).
  FIELDS = %w[name instructions routing_description handoff_message capabilities knowledge_scope knowledge_item_ids
              provider model schedule out_of_hours_message handoff_team_id].freeze

  attr_accessor :target

  # texts: the messages of the person, oldest first, the question last.
  def initialize(account, texts)
    @account = account
    @target = pick_target(Array(texts).map(&:to_s))
  end

  def agents
    @agents ||= CrmAiAgent.where(account_id: @account.id).includes(:inboxes).order(:name, :id).to_a
  end

  # The configuration of the target the change starts from: its draft, when there is one.
  def base_config
    return if @target.nil?

    config = @target.draft.present? ? Crm::AiAgents::Config.without_gone(@target, @target.draft) : Crm::AiAgents::Config.of(@target)
    config.slice(*FIELDS)
  end

  def draft?
    @target&.draft.present?
  end

  def to_h
    {
      agents: agents.map { |agent| agent_summary(agent) },
      agent_to_adjust: @target && { id: @target.id, has_draft: draft?, config: base_config },
      inboxes: @account.inboxes.order(:id).limit(MAX_INBOXES).map { |inbox| { id: inbox.id, name: inbox.name, channel: inbox.channel_type } },
      teams: Team.where(account_id: @account.id).order(:id).limit(MAX_TEAMS).map { |team| { id: team.id, name: team.name } },
      knowledge_articles: articles,
      providers: providers,
      capabilities: CrmAiAgent::CAPABILITIES,
      time_zone: Crm::AiAgents::Schedule.time_zone(@account)&.name
    }
  end

  def inbox_names(ids)
    @account.inboxes.where(id: Array(ids).map(&:to_i)).order(:id).pluck(:name)
  end

  def ready_providers
    @ready_providers ||= Crm::Ai::AccountProvider.ready_providers(@account) & Crm::Ai::AccountProvider::PROVIDERS
  end

  # The account has a main AI (Crm::Ai::AccountChain).
  def account_ai?
    return @account_ai if defined?(@account_ai)

    @account_ai = Crm::Ai::Readiness.new(@account).main?
  end

  private

  def agent_summary(agent)
    { id: agent.id, name: agent.name, enabled: agent.enabled, inboxes: agent.inboxes.map(&:name),
      routing_description: agent.routing_description.to_s.truncate(200).presence }.compact
  end

  # Articles every agent may read (the ones of another agent stay out).
  def articles
    CrmKnowledgeItem.where(account_id: @account.id, active: true, crm_ai_agent_id: nil).order(:id).limit(MAX_ARTICLES)
                    .pluck(:id, :title).map { |id, title| { id: id, title: title.to_s.truncate(120) } }
  end

  def providers
    ready_providers.map do |provider|
      { provider: provider, default_model: Crm::Ai::AccountProvider.default_model_for(provider),
        models: Crm::Ai::Pricing.models_for(provider).first(20) }
    end
  end

  def pick_target(texts)
    return agents.first if agents.one?

    texts.reverse_each do |text|
      named = agents.select { |agent| named?(text, agent.name) }
      return named.max_by { |agent| agent.name.length } if named.any?
    end
    nil
  end

  def named?(text, name)
    name = plain(name)
    name.length >= 3 && " #{plain(text)} ".include?(" #{name} ")
  end

  def plain(text)
    I18n.transliterate(text.to_s).downcase.gsub(/[^a-z0-9 ]/, ' ').squish
  end
end
