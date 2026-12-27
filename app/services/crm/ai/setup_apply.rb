# Saves the proposal of the "Configuração inicial" assistant after the
# administrator reviewed and edited it: the facts go to the company memory, the
# articles to the knowledge base and the agent is created turned off, linked to
# no inbox, with the main AI of the account or, without one, the provider of the
# interview and its cheapest model. All or
# nothing: a fact, article or agent that does not pass its checks saves none
# (ActiveRecord::RecordInvalid with a readable message).
#
#   Crm::Ai::SetupApply.new(account, user: user).perform(facts: [...], articles: [{ title:, content: }],
#                                                        agent: { name:, instructions:, handoff_message: },
#                                                        provider: 'gemini')
#   # => { agent: CrmAiAgent, facts_count: 2, articles_count: 1 }
class Crm::Ai::SetupApply
  class Invalid < StandardError; end

  def initialize(account, user:)
    @account = account
    @user = user
  end

  def perform(facts:, articles:, agent:, provider:)
    facts = Array(facts).map { |fact| fact.to_s.squish }.compact_blank
    articles = Array(articles).map { |article| article.to_h.stringify_keys.slice('title', 'content') }
    check_sizes!(facts, articles, agent)

    CrmAiAgent.transaction do
      facts.each { |fact| CrmCompanyMemory.create!(account: @account, content: fact, source: 'manual', created_by: @user, updated_by: @user) }
      articles.each { |article| create_article!(article) }
      { agent: create_agent!(agent.to_h.stringify_keys, provider.to_s), facts_count: facts.size, articles_count: articles.size }
    end
  end

  private

  def check_sizes!(facts, articles, agent)
    if facts.size > Crm::Ai::SetupAssistant::MAX_FACTS || articles.size > Crm::Ai::SetupAssistant::MAX_ARTICLES
      raise Invalid, I18n.t('crm_setup.errors.too_many', facts: Crm::Ai::SetupAssistant::MAX_FACTS,
                                                         articles: Crm::Ai::SetupAssistant::MAX_ARTICLES)
    end
    raise Invalid, I18n.t('crm_setup.errors.agent_blank') if agent.blank?
  end

  def create_article!(article)
    CrmKnowledgeItem.create!(account: @account, title: article['title'], content: article['content'], source: 'manual',
                             created_by: @user, updated_by: @user)
  end

  # Born off: the administrator tests it, links an inbox and turns it on.
  def create_agent!(attributes, provider)
    provider = Crm::Ai::AccountProvider::ACCOUNT if Crm::Ai::Readiness.new(@account).main?
    agent = CrmAiAgent.new(account: @account, enabled: false)
    Crm::AiAgents::Config.apply!(agent, attributes.slice('name', 'instructions', 'handoff_message')
                                                  .merge('provider' => provider, 'model' => model_for(provider)))
    Crm::AiAgents::Versions.new(agent, user: @user).record('created')
    agent
  end

  def model_for(provider)
    Crm::Ai::AccountProvider.default_model_for(provider) if Crm::Ai::AccountProvider::PROVIDERS.include?(provider)
  end
end
