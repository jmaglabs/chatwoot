# Answers the last customer message of a conversation with the inbox AI agent.
#
# It answers only when the inbox has an enabled agent, no human is assigned,
# no handoff pauses the conversation and the reply limit is not reached. A
# newer customer message wins (debounce), and the reply is unique per
# customer message (one Crm::Outbound source per customer message). Replies go
# through Crm::Outbound, so the inbox CrmSendGuard applies. The provider call
# runs outside the conversation lock; the answer re-checks everything inside it.
class Crm::AiAgents::Responder
  HISTORY_LIMIT = 20
  MAX_TOKENS = 800
  TEMPERATURE = 0.3
  MESSAGE_CHARS = 2_000

  def initialize(message)
    @message = message
    @conversation = Conversation.find(message.conversation_id)
  end

  def perform
    agent = answerable_agent
    return if agent.nil?
    return reply_limit_handoff(agent) if reply_limit_reached?(agent)

    result = client(agent).chat(messages: history, system: system_prompt(agent), tools: tools(agent),
                                temperature: TEMPERATURE, max_tokens: MAX_TOKENS)
    @conversation.with_lock do
      @conversation.reload
      next unless answerable_agent&.id == agent.id

      handle_result(agent, result)
    end
  end

  private

  def answerable_agent
    return unless customer_message?
    return if newer_customer_message? || already_answered? || with_people?

    CrmAiAgent.active_for(@conversation.inbox)
  end

  def with_people?
    @conversation.assignee_id.present? || @conversation.resolved? || @conversation.snoozed? ||
      CrmAiHandoff.paused_for?(@conversation)
  end

  def customer_message?
    @message.incoming? && !@message.private? && @message.content.present?
  end

  def newer_customer_message?
    @conversation.messages.incoming.where(private: false).exists?(['id > ?', @message.id])
  end

  def already_answered?
    Crm::AiAgents.answered?(@conversation, @message.id)
  end

  # AI answers (sent or queued, one per customer message) since the
  # conversation was last given back to the AI.
  def reply_limit_reached?(agent)
    scope = Crm::AiAgents.outbound_rows(@conversation).counting
    released_at = CrmAiHandoff.where(conversation_id: @conversation.id, status: 'released').maximum(:released_at)
    scope = scope.where('crm_outbound_messages.created_at > ?', released_at) if released_at
    scope.distinct.count(:source_id) >= agent.max_replies_per_conversation
  end

  def reply_limit_handoff(agent)
    @conversation.with_lock do
      next if CrmAiHandoff.paused_for?(@conversation)

      handoff(agent, 'reply_limit', nil, agent.handoff_message)
    end
  end

  def handle_result(agent, result)
    return handoff(agent, 'ai_unavailable', unavailable_summary(result), nil) unless result.ok?

    call = result.tool_calls.find { |tool_call| tool_call[:name].to_s == Crm::AiAgents::HandoffTool.tool_name }
    if call
      arguments = call[:arguments].to_h.stringify_keys
      reason = Crm::AiAgents::HandoffTool.normalize_reason(arguments['reason'])
      # Only the configured handoff message reaches the customer, never the model text.
      return handoff(agent, reason, arguments['summary'], agent.handoff_message)
    end
    return handoff(agent, 'ai_unavailable', 'empty_reply', nil) if result.content.blank?

    deliver(agent, result.content)
  end

  def unavailable_summary(result)
    (result.blocked_reason || result.error_code).to_s
  end

  def handoff(agent, reason, summary, customer_message)
    Crm::AiAgents::Handoff.new(agent: agent, conversation: @conversation, reason: reason, summary: summary,
                               customer_message: customer_message, source_message: @message).perform
  end

  def deliver(agent, content)
    Crm::AiAgents.send_to_customer(agent: agent, conversation: @conversation, content: content, source_message_id: @message.id)
  end

  def client(agent)
    Crm::Ai::Client.new(account: @conversation.account, feature: 'agent', source: agent, conversation: @conversation)
  end

  def tools(agent)
    agent.capability?('handoff') ? [Crm::AiAgents::HandoffTool] : []
  end

  def history
    messages = @conversation.messages.where(private: false, message_type: %i[incoming outgoing])
                            .where.not(content: [nil, '']).where(id: ..@message.id)
                            .reorder(id: :desc).limit(HISTORY_LIMIT).to_a.reverse
    messages.map do |message|
      { role: message.incoming? ? 'user' : 'assistant', content: message.content.to_s.truncate(MESSAGE_CHARS) }
    end
  end

  def system_prompt(agent)
    [
      "You are #{agent.name}, a customer service assistant. Answer in the customer's language, briefly and politely.",
      'Use only the instructions and knowledge below. Never invent prices, policies or facts.',
      'If you cannot help, or the customer asks for a person, call the handoff tool.',
      section('Instructions', agent.instructions),
      section('Knowledge', agent.knowledge)
    ].compact.join("\n\n")
  end

  def section(title, text)
    return if text.blank?

    "## #{title}\n#{text}"
  end
end
