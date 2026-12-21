# Who may answer one customer message right now: asked before the turn and again,
# inside the conversation lock, before anything the AI wrote is used.
#
# conversation: the object the turn reloads, so that the guard sees what changed.
class Crm::AiAgents::TurnGuard
  def initialize(message, conversation)
    @message = message
    @conversation = conversation
  end

  # The agent in charge, or nil when nobody must answer (any more).
  def agent
    return if !customer_message? || already_answered? || not_for_ai?

    agent = CrmAiAgent.for_conversation(@conversation)
    agent if agent && answers?(agent) && !newer_message?(agent)
  end

  # In this turn the conversation goes to another agent, which answers the message whatever is in it.
  def passed_on!
    @passed_on = true
  end

  # Only what this agent answers counts: the job of that message answers everything.
  def newer_message?(agent)
    newer = @conversation.messages.incoming.where(private: false).where('messages.id > ?', @message.id)
    Crm::AiAgents::Media.readable_by(agent, newer).exists?
  end

  # Why the answer just written is not for this agent to give any more.
  def why_not(agent)
    return 'newer_message' if newer_message?(agent)
    return 'already_answered' if already_answered?
    return 'conversation_closed' if closed?
    return Crm::AiAgents::HUMAN_TOOK_OVER if with_people?

    refusal = contact_refusal
    return refusal if refusal

    CrmAiAgent.for_conversation(@conversation) ? 'agent_changed' : 'ai_turned_off'
  end

  # AI answers (sent or queued, one per customer message) since the
  # conversation was last given back to the AI, whichever agents gave them.
  def reply_limit_reached?
    scope = Crm::AiAgents.outbound_rows(@conversation).counting
    released_at = CrmAiHandoff.where(conversation_id: @conversation.id, status: 'released').maximum(:released_at)
    scope = scope.where('crm_outbound_messages.created_at > ?', released_at) if released_at
    scope.distinct.count(:source_id) >= @conversation.inbox.ai_reply_limit
  end

  private

  def customer_message?
    @message.incoming? && !@message.private?
  end

  # A message with only an audio or a photo is for an agent that reads it.
  def answers?(agent)
    @passed_on || Crm::AiAgents::Media.readable_by(agent, Message.where(id: @message.id)).exists?
  end

  def with_people?
    @conversation.assignee_id.present? || closed? || CrmAiHandoff.paused_for?(@conversation)
  end

  def not_for_ai?
    with_people? || blacklisted? || ai_blocked?
  end

  # The team marked this contact so that the AI never answers it.
  # The team keeps the AI away from this person: blacklist, or "Bloquear IA".
  def contact_refusal
    return ContactBlacklist::CODE if blacklisted?

    CrmContactAiBlock::CODE if ai_blocked?
  end

  def ai_blocked?
    CrmContactAiBlock.blocked?(@conversation.contact_id)
  end

  def blacklisted?
    ContactBlacklist.blocked?(@conversation.contact)
  end

  def closed?
    @conversation.resolved? || @conversation.snoozed?
  end

  def already_answered?
    Crm::AiAgents.answered?(@conversation, @message.id)
  end
end
