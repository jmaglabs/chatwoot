# Answers the last customer message of a conversation with the AI agent in
# charge of it (CrmAiAgent.for_conversation: the inbox triage agent, or the
# agent the conversation was passed to).
#
# It answers only when the inbox has a linked agent, no human is assigned,
# no handoff pauses the conversation and the reply limit is not reached. A
# newer customer message wins (debounce), and the reply is unique per
# customer message (one Crm::Outbound source per customer message). Replies go
# through Crm::Outbound, so the inbox CrmSendGuard applies. The provider call
# runs outside the conversation lock; the answer re-checks everything inside it.
#
# An agent with routes may pass the conversation to one of its targets
# (transfer_to_agent): the target then answers the same customer message, up to
# MAX_TRANSFERS passes per message. The model text of a transfer never reaches
# the customer.
#
# Agents with action capabilities may also move the card, open a case or start
# and stop a follow-up in the same answer (Crm::AiAgents::Actions).
#
# Besides its own instructions and knowledge, every agent reads the account
# knowledge base and the contact memory (Crm::Ai::Context).
class Crm::AiAgents::Responder
  MAX_TRANSFERS = 2
  HISTORY_LIMIT = 20
  MAX_TOKENS = 800
  TEMPERATURE = 0.3
  MESSAGE_CHARS = 2_000

  def initialize(message)
    @message = message
    @conversation = Conversation.find(message.conversation_id)
  end

  def perform
    return unless AccountModules.enabled?(@conversation.account, 'ai_agents')

    agent = answerable_agent
    return if agent.nil?
    return reply_limit_handoff(agent) if reply_limit_reached?(agent)

    answer(agent, 0)
  end

  private

  def answer(agent, transfers)
    result = client(agent).chat(messages: history, system: system_prompt(agent, transfers), tools: tools(agent, transfers),
                                temperature: TEMPERATURE, max_tokens: MAX_TOKENS)
    next_agent = nil
    action_calls = []
    @conversation.with_lock do
      @conversation.reload
      next unless answerable_agent&.id == agent.id

      action_calls = result.tool_calls if result.ok?
      next_agent = handle_result(agent, result, transfers)
    end
    # Card, case and follow-up writes run outside the conversation lock, only
    # when this answer was the one accounted.
    Crm::AiAgents::Actions.new(agent: agent, conversation: @conversation).apply(action_calls) if action_calls.any?
    answer(next_agent, transfers + 1) if next_agent
  end

  def answerable_agent
    return unless customer_message?
    return if newer_customer_message? || already_answered? || with_people?

    CrmAiAgent.for_conversation(@conversation)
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

  # Returns the agent that must answer next (after a transfer), else nil.
  def handle_result(agent, result, transfers)
    unless result.ok?
      handoff(agent, 'ai_unavailable', unavailable_summary(result), nil)
      return
    end

    call = tool_call(result, Crm::AiAgents::HandoffTool.tool_name)
    if call
      arguments = call[:arguments].to_h.stringify_keys
      reason = Crm::AiAgents::HandoffTool.normalize_reason(arguments['reason'])
      # Only the configured handoff message reaches the customer, never the model text.
      handoff(agent, reason, arguments['summary'], agent.handoff_message)
      return
    end

    call = tool_call(result, Crm::AiAgents::TransferTool.tool_name) if transfer_allowed?(agent, transfers)
    return transfer(agent, call[:arguments].to_h.stringify_keys) if call

    reply(agent, result.content)
  end

  def reply(agent, content)
    if content.blank?
      handoff(agent, 'ai_unavailable', 'empty_reply', nil)
    else
      deliver(agent, content)
    end
    nil
  end

  def tool_call(result, name)
    result.tool_calls.find { |call| call[:name].to_s == name }
  end

  # The target must be one of the agent routes; otherwise people take over.
  def transfer(agent, arguments)
    target = agent.route_targets.find_by(id: arguments['agent_id'].to_s.strip.to_i)
    if target.nil?
      handoff(agent, 'ai_unavailable', 'invalid_transfer', nil)
      return
    end

    CrmAiConversationAgent.assign!(@conversation, target, from: agent)
    add_transfer_note(agent, target, arguments['summary'])
    target
  end

  def add_transfer_note(agent, target, summary)
    Messages::MessageBuilder.new(agent.agent_bot, @conversation,
                                 { content: transfer_note(agent, target, summary), private: true, message_type: :outgoing }).perform
  end

  def transfer_note(agent, target, summary)
    locale = @conversation.account.locale.to_s
    I18n.with_locale(I18n.locale_available?(locale) ? locale : I18n.default_locale) do
      I18n.t('crm_ai_agents.transfer.note', from: agent.name, to: target.name, summary: summary.to_s.strip.presence || '-')
    end
  end

  def transfer_allowed?(agent, transfers)
    transfers < MAX_TRANSFERS && agent.route_targets.exists?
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
    Crm::Ai::Client.new(account: @conversation.account, feature: 'agent', source: agent, conversation: @conversation,
                        model: agent.model)
  end

  def tools(agent, transfers)
    list = agent.capability?('handoff') ? [Crm::AiAgents::HandoffTool] : []
    list << Crm::AiAgents::TransferTool if transfer_allowed?(agent, transfers)
    list + actions(agent).tools
  end

  def history
    @history ||= load_history
  end

  def load_history
    messages = @conversation.messages.where(private: false, message_type: %i[incoming outgoing])
                            .where.not(content: [nil, '']).where(id: ..@message.id)
                            .reorder(id: :desc).limit(HISTORY_LIMIT).to_a.reverse
    messages.map do |message|
      { role: message.incoming? ? 'user' : 'assistant', content: message.content.to_s.truncate(MESSAGE_CHARS) }
    end
  end

  def system_prompt(agent, transfers)
    [
      "You are #{agent.name}, a customer service assistant. Answer in the customer's language, briefly and politely.",
      'Use only the instructions and knowledge below. Never invent prices, policies or facts.',
      'If you cannot help, or the customer asks for a person, call the handoff tool.',
      routes_section(agent, transfers),
      actions(agent).prompt_section,
      section('Instructions', agent.instructions),
      section('Knowledge', agent.knowledge),
      *ai_context.sections
    ].compact.join("\n\n")
  end

  # Account knowledge base and contact memory (Crm::Ai::Context), matched to
  # the recent customer messages. The same for every agent of a transfer.
  def ai_context
    @ai_context ||= Crm::Ai::Context.new(conversation: @conversation, query: recent_customer_text)
  end

  def recent_customer_text
    history.select { |item| item[:role] == 'user' }.last(5).pluck(:content).join("\n")
  end

  def actions(agent)
    @actions ||= {}
    @actions[agent.id] ||= Crm::AiAgents::Actions.new(agent: agent, conversation: @conversation)
  end

  def routes_section(agent, transfers)
    return unless transfer_allowed?(agent, transfers)

    lines = agent.route_targets.order(:id).map do |target|
      "- id #{target.id}: #{target.name}#{": #{target.routing_description}" if target.routing_description.present?}"
    end
    "## Agents you can pass to\nWhen the customer need matches one of these agents better than you, " \
      "call transfer_to_agent with its id instead of answering.\n#{lines.join("\n")}"
  end

  def section(title, text)
    return if text.blank?

    "## #{title}\n#{text}"
  end
end
