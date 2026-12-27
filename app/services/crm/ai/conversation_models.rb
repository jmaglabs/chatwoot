# The AI that reads each conversation: the one of the agent that answers in it, else the one
# of "Funções sem agente" (as Crm::Ai::AccountProvider.resolve, for many at once).
#
#   models = Crm::Ai::ConversationModels.new(account)
#   models.of(ids)     # => { 12 => ['openai', 'gpt-6.1-sol'], 13 => ['anthropic', 'claude-sonnet-5-5'] }
#   models.shares(ids) # => { ['anthropic', 'claude-sonnet-5-5'] => 0.95, ['openai', 'gpt-6.1-sol'] => 0.05 }
class Crm::Ai::ConversationModels
  def initialize(account)
    @account = account
    @models = {}
  end

  def of(ids)
    inboxes = @account.conversations.where(id: ids).pluck(:id, :inbox_id).to_h
    agents = CrmAiAgent.entry_agents(@account.inboxes.where(id: inboxes.values.uniq).to_a)
    moved = CrmAiConversationAgent.where(conversation_id: ids).pluck(:conversation_id).to_set
    inboxes.to_h do |id, inbox_id|
      agent = agents[inbox_id]
      agent = CrmAiAgent.for_conversation(Conversation.find(id)) if agent && moved.include?(id)
      [id, model_of(agent)]
    end
  end

  # How much of these conversations each AI reads, for an estimate; the most used first.
  # Without conversations, the AI of "Funções sem agente", or of the first agent.
  def shares(ids)
    used = of(ids).values.select(&:last)
    return { default => 1.0 } if used.empty?

    used.tally.sort_by { |_model, count| -count }.to_h.transform_values { |count| count / used.size.to_f }
  end

  private

  def model_of(agent)
    @models[agent&.id] ||= Crm::Ai::AccountProvider.resolve(@account, agent: agent).then { |used| [used.provider, used.model] }
  end

  def default
    chosen = Crm::Ai::AccountProvider.without_agent(@account)
    return [chosen.provider, chosen.model] if chosen.model

    first = CrmAiAgent.where(account_id: @account.id).where.not(provider: nil).order(:id).first
    first ? model_of(first) : [nil, nil]
  end
end
