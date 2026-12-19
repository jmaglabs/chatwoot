# Answers the last customer message of a conversation with the AI agent in
# charge of it (CrmAiAgent.for_conversation: the one that answers first in the
# inbox, or the agent the conversation was passed to).
#
# It answers only when the inbox has a linked agent, no human is assigned,
# no handoff pauses the conversation and the reply limit is not reached. A
# newer customer message wins (debounce), and the reply is unique per
# customer message (one Crm::Outbound source per customer message). Replies go
# through Crm::Outbound, so the inbox CrmSendGuard applies. The provider call
# runs outside the conversation lock; the answer re-checks everything inside it.
#
# In an inbox with a router (CrmAiRouter), the router first chooses the agent of
# each message (Crm::AiAgents::RouterTurn), once per message.
#
# An agent with routes may pass the conversation to one of its targets
# (transfer_to_agent): the target then answers the same customer message, up to
# MAX_TRANSFERS passes per message. The model text of a transfer never reaches
# the customer.
#
# Agents with action capabilities may also move the card, open a case or start
# and stop a follow-up in the same answer (Crm::AiAgents::Actions).
#
# Besides its own instructions, every agent reads the contact memory and what it
# may read of the knowledge base (Crm::Ai::Context).
#
# Each turn leaves its trail in a CrmAiRun (Crm::AiAgents::RunRecorder).
class Crm::AiAgents::Responder
  MAX_TRANSFERS = 2

  def initialize(message)
    @message = message
    @conversation = Conversation.find(message.conversation_id)
  end

  def perform
    return unless AccountModules.enabled?(@conversation.account, 'ai_agents')

    agent = answerable_agent
    return if agent.nil?

    Crm::AiAgents::RunRecorder.record(conversation: @conversation, kind: CrmAiRun::MESSAGE, source_id: @message.id, agent: agent) do |run|
      @run = run
      next reply_limit_handoff(agent) if reply_limit_reached?

      agent = routed(agent)
      answer(agent, 0) if agent
    end
  end

  private

  # The agent the router of the inbox chose, or the same one without a router.
  # nil when nobody must answer any more.
  def routed(agent)
    turn = Crm::AiAgents::RouterTurn.new(@conversation, history)
    choice = turn.choose
    return agent if choice.nil?

    @conversation.with_lock do
      @conversation.reload
      @run.router(choice)
      current = answerable_agent
      next not_used(nil) if current.nil?
      # Meanwhile the conversation got another agent, or the chosen one was turned off.
      next current if current.id != agent.id || !choice.agent.reload.enabled?

      turn.apply!(choice, @message.id)
      @came_from = choice.from
      choice.agent
    end
  end

  def answer(agent, transfers)
    result = ask(agent, transfers)
    next_agent = nil
    action_calls = []
    @conversation.with_lock do
      @conversation.reload
      unless answerable_agent&.id == agent.id
        next_agent = replacement_for(agent, transfers)
        not_used(next_agent)
        next
      end

      action_calls = result.tool_calls if result.ok?
      next_agent = handle_result(agent, result, transfers)
    end
    # Card, case and follow-up writes run outside the conversation lock, only
    # when this answer was the one accounted.
    apply_actions(agent, action_calls) if action_calls.any?
    answer(next_agent, transfers + 1) if next_agent
  end

  def ask(agent, transfers)
    request = prompt(agent, transfers).request(history)
    @run.context(agent, history, ai_context(agent))
    client(agent).chat(**request).tap { |result| @run.model_call(agent, result) }
  end

  def apply_actions(agent, calls)
    actions = Crm::AiAgents::Actions.new(agent: agent, conversation: @conversation)
    actions.apply(calls)
  ensure
    @run.actions(agent, actions.results)
  end

  # Another agent is in charge now, but it only goes on from here as a replacement.
  def not_used(next_agent)
    reason = not_used_reason
    reason == 'agent_changed' && next_agent.nil? ? @run.left_unanswered(reason) : @run.not_used(reason)
    nil
  end

  # Why the answer just written is not for this agent to give any more.
  def not_used_reason
    return 'newer_message' if newer_customer_message?
    return 'already_answered' if already_answered?
    return 'conversation_closed' if @conversation.resolved? || @conversation.snoozed?

    return Crm::AiAgents::HUMAN_TOOK_OVER if with_people?

    CrmAiAgent.for_conversation(@conversation) ? 'agent_changed' : 'ai_turned_off'
  end

  # The agent was turned off while it was writing: whoever answers here now takes the message.
  def replacement_for(agent, transfers)
    answerable_agent if transfers < MAX_TRANSFERS && !agent.reload.enabled?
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
  # conversation was last given back to the AI, whichever agents gave them.
  def reply_limit_reached?
    scope = Crm::AiAgents.outbound_rows(@conversation).counting
    released_at = CrmAiHandoff.where(conversation_id: @conversation.id, status: 'released').maximum(:released_at)
    scope = scope.where('crm_outbound_messages.created_at > ?', released_at) if released_at
    scope.distinct.count(:source_id) >= @conversation.inbox.ai_reply_limit
  end

  def reply_limit_handoff(agent)
    @conversation.with_lock do
      next @run.not_used(Crm::AiAgents::HUMAN_TOOK_OVER) if CrmAiHandoff.paused_for?(@conversation)

      handoff(agent, 'reply_limit', nil, agent.handoff_message)
    end
  end

  # Returns the agent that must answer next (after a transfer), else nil.
  def handle_result(agent, result, transfers)
    unless result.ok?
      handoff(agent, 'ai_unavailable', result.problem, nil)
      return
    end

    call = tool_call(result, Crm::AiAgents::HandoffTool.tool_name)
    if call
      arguments = call[:arguments].to_h.stringify_keys
      reason = Crm::AiAgents::HandoffTool.normalize_reason(arguments['reason'])
      # Only a fixed text reaches the customer, never the model text.
      handoff(agent, reason, arguments['summary'], Crm::AiAgents::HandoffTool.customer_message(agent, arguments['reason']))
      return
    end

    call = tool_call(result, Crm::AiAgents::TransferTool.tool_name) if targets(agent, transfers).any?
    return transfer(agent, call[:arguments].to_h.stringify_keys, transfers) if call

    reply(agent, result.content)
  end

  def reply(agent, content)
    if content.blank?
      @run.failed('empty_reply')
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
  def transfer(agent, arguments, transfers)
    target = targets(agent, transfers).find { |item| item.id == arguments['agent_id'].to_s.strip.to_i }
    if target.nil?
      @run.failed('invalid_transfer')
      handoff(agent, 'ai_unavailable', 'invalid_transfer', nil)
      return
    end

    CrmAiConversationAgent.assign!(@conversation, target, from: agent, on_purpose: true)
    @came_from = agent
    Crm::AiAgents.add_note(agent, @conversation, 'crm_ai_agents.transfer.note',
                           from: agent.name, to: target.name, summary: arguments['summary'].to_s.strip.presence || '-')
    @run.transfer(agent, target)
    target
  end

  # Agents this one may pass the message to: only the ones turned on.
  def targets(agent, transfers)
    transfers < MAX_TRANSFERS ? agent.route_targets.where(enabled: true).order(:id).to_a : []
  end

  def handoff(agent, reason, summary, customer_message)
    Crm::AiAgents::Handoff.new(agent: agent, conversation: @conversation, reason: reason, summary: summary,
                               customer_message: customer_message, source_message: @message).perform
    @run.handoff(agent, reason)
  end

  def deliver(agent, content)
    Crm::AiAgents.send_to_customer(agent: agent, conversation: @conversation, content: content, source_message_id: @message.id)
    @run.replied(agent)
  end

  def client(agent)
    Crm::Ai::Client.new(account: @conversation.account, feature: 'agent', source: agent, conversation: @conversation,
                        agent: agent)
  end

  def prompt(agent, transfers)
    Crm::AiAgents::Prompt.new(agent: agent, context: ai_context(agent), targets: targets(agent, transfers), came_from: @came_from&.name,
                              actions: Crm::AiAgents::Actions.new(agent: agent, conversation: @conversation))
  end

  def history
    @history ||= Crm::AiAgents::Transcript.call(@conversation, up_to_id: @message.id)
  end

  # Knowledge base and contact memory (Crm::Ai::Context), matched to the recent
  # customer messages. After a transfer, the base is the one of the new agent.
  def ai_context(agent)
    @ai_contexts ||= {}
    @ai_contexts[agent.id] ||= Crm::Ai::Context.new(conversation: @conversation, agent: agent,
                                                    query: Crm::AiAgents::Prompt.recent_customer_text(history))
  end
end
