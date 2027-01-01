# The agent store: ready agents of marketing and sales that an account hires in
# one click, and the agents it creates from the interview. Either way the agent
# is born turned off, linked to no inbox and with no action beyond handing a
# conversation to a person. Name, description, skills and instructions of each
# template are in config/locales/crm_ai_store.*.yml, in the account's language.
class Crm::AiAgents::Store
  TEMPLATES = { 'writer' => 'marketing', 'copywriter' => 'marketing', 'designer' => 'marketing',
                'traffic' => 'marketing', 'social' => 'marketing', 'seller' => 'sales' }.freeze

  def self.text(key, field)
    I18n.t("crm_ai_store.templates.#{key}.#{field}")
  end

  def initialize(account, user:)
    @account = account
    @user = user
  end

  # template key => the agent of the account hired from it.
  def hired
    CrmAiAgent.where(account_id: @account.id, store_key: TEMPLATES.keys).index_by(&:store_key)
  end

  # Hiring twice gives the same agent.
  def hire(key)
    key = key.to_s
    return unless TEMPLATES.key?(key)

    hired[key] || create!({ 'name' => self.class.text(key, :name), 'routing_description' => self.class.text(key, :tagline),
                            'instructions' => self.class.text(key, :instructions),
                            'handoff_message' => self.class.text(key, :handoff_message).presence }, store_key: key)
  rescue ActiveRecord::RecordNotUnique
    hired[key]
  end

  # attributes: name, routing_description, instructions, handoff_message.
  # provider: the one of the interview, used when the account has no main AI.
  def create!(attributes, provider: nil, store_key: nil)
    provider = provider_for(provider)
    CrmAiAgent.transaction do
      agent = CrmAiAgent.new(account: @account, enabled: false, store_key: store_key)
      Crm::AiAgents::Config.apply!(agent, attributes.merge('provider' => provider, 'model' => model_for(provider)))
      Crm::AiAgents::Versions.new(agent, user: @user).record('created')
      agent
    end
  end

  private

  # The main AI of the account; without one, the cheapest provider it has a key
  # of. Without any key there is no agent: the check of the provider says why.
  def provider_for(asked)
    return Crm::Ai::AccountProvider::ACCOUNT if Crm::Ai::Readiness.new(@account).main?

    choices = Crm::Ai::SetupAssistant.providers(@account)
    choices.include?(asked.to_s) ? asked.to_s : choices.first
  end

  def model_for(provider)
    Crm::Ai::AccountProvider.default_model_for(provider) if Crm::Ai::AccountProvider::PROVIDERS.include?(provider)
  end
end
