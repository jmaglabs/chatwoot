# Whether a provider and model chosen in the account can answer now, for many choices at once (lists
# of agents, routers and inboxes). With a main AI, a choice whose own key is gone still answers.
#
#   readiness = Crm::Ai::Readiness.new(account)
#   readiness.ready?(agent) # => true or false (agents, routers: whoever has provider and model)
class Crm::Ai::Readiness
  def initialize(account, settings: nil)
    @account = account
    @settings = settings || CrmAiSetting.for(account)
  end

  def ready?(record)
    choice_ready?(record.provider, record.model)
  end

  def choice_ready?(provider, model)
    return false if provider.blank?

    main? || (model.present? && providers.include?(provider))
  end

  # Any AI of the account: an agent or AI without an agent.
  def any?
    return true if choice_ready?(@settings.agentless_provider, @settings.agentless_model)

    agents = CrmAiAgent.where(account_id: @account.id)
    main? ? agents.where.not(provider: [nil, '']).exists? : agents.where(provider: providers).where.not(model: nil).exists?
  end

  # An AI in use whose key was not refused a moment ago: a reading of many conversations can go on.
  def any_working?
    choices = CrmAiAgent.where(account_id: @account.id).distinct.pluck(:provider, :model)
    choices << [@settings.agentless_provider, @settings.agentless_model]
    choices.uniq.any? do |provider, model|
      chain.candidates(Crm::Ai::AccountProvider.choose(@account, provider, model, settings: @settings)).any? { |item| !item.resting? }
    end
  end

  def main?
    chain.main.present?
  end

  def providers
    @providers ||= Crm::Ai::AccountProvider.ready_providers(@account)
  end

  private

  def chain
    @chain ||= Crm::Ai::AccountChain.new(@account, settings: @settings)
  end
end
