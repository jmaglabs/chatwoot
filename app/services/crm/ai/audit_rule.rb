# A mistake of an AI agent found by the daily audit becomes a pending
# CrmKnowledgeSuggestion of kind 'instruction' for that agent: only an
# administrator adds it to the agent's instructions (Agente de IA >
# Conhecimento > Sugestões). Skipped when the queue is full, the agent's
# instructions have no room or the same text already waits for review.
class Crm::Ai::AuditRule
  # The text added on approval keeps a blank line before it.
  SEPARATOR_CHARS = 2
  MIN_ROOM = 100

  def initialize(account)
    @account = account
    @pending = {}
  end

  def suggest(subject, rule)
    agent = subject.crm_ai_agent
    return false if agent.nil? || rule.nil? || CrmKnowledgeSuggestion.queue_full?(@account)

    room = room_for(agent)
    content = rule[:content].truncate(room, omission: '')
    return false if room < MIN_ROOM || pending(agent).any? { |known| known.casecmp?(content) }

    pending(agent) << content
    CrmKnowledgeSuggestion.create!(account: @account, kind: 'instruction', crm_ai_agent: agent,
                                   source_conversation: subject.conversation, title: rule[:title], content: content)
  end

  private

  def room_for(agent)
    current = agent.instructions.to_s.strip
    free = CrmAiAgent::MAX_INSTRUCTIONS - current.length - (current.empty? ? 0 : SEPARATOR_CHARS)
    [free, CrmKnowledgeSuggestion::MAX_INSTRUCTION].min
  end

  def pending(agent)
    @pending[agent.id] ||= CrmKnowledgeSuggestion.where(account_id: @account.id, crm_ai_agent_id: agent.id)
                                                 .instructions.pending.pluck(:content)
  end
end
