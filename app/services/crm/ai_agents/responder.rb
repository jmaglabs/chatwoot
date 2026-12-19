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
# Besides its own instructions, every agent reads the contact memory and what it
# may read of the knowledge base (Crm::Ai::Context).
#
# An agent may also read the audios and see the photos of the customer (Crm::AiAgents::Media).
# When it cannot, a person takes over: the agent never guesses what is in them.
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
      reply_limit_reached? ? reply_limit_handoff(agent) : answer(agent, 0)
    end
  end

  private

  def answer(agent, transfers)
    result = read_and_ask(agent, transfers)
    return if result.nil?

    next_agent = nil
    action_calls = []
    @conversation.with_lock do
      @conversation.reload
      unless answerable_agent&.id == agent.id
        next_agent = replacement_for(agent, transfers)
        not_used(agent, next_agent)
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

  # nil when the customer wrote again while an audio was transcribed: that message gets the answer.
  def read_and_ask(agent, transfers)
    problem = reading.problem(agent)
    return problem if problem
    return ask(agent, transfers) unless reading.transcribed?(agent) && newer_customer_message?(agent)

    @run.not_used('newer_message')
    nil
  end

  def ask(agent, transfers)
    history = reading.history(agent)
    request = prompt(agent, transfers).request(history)
    @run.context(agent, history, reading.context(agent))
    client(agent).chat(**request).tap { |result| @run.model_call(agent, result) }
  end

  def apply_actions(agent, calls)
    actions = Crm::AiAgents::Actions.new(agent: agent, conversation: @conversation)
    actions.apply(calls)
  ensure
    @run.actions(agent, actions.results)
  end

  # Another agent is in charge now, but it only goes on from here as a replacement.
  def not_used(agent, next_agent)
    reason = not_used_reason(agent)
    reason == 'agent_changed' && next_agent.nil? ? @run.left_unanswered(reason) : @run.not_used(reason)
  end

  # Why the answer just written is not for this agent to give any more.
  def not_used_reason(agent)
    return 'newer_message' if newer_customer_message?(agent)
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
    return if already_answered? || with_people?

    agent = CrmAiAgent.for_conversation(@conversation)
    agent if agent && answers?(agent) && !newer_customer_message?(agent)
  end

  def customer_message?
    @message.incoming? && !@message.private?
  end

  # A message with only an audio or a photo is for an agent that reads it, or
  # for the one that received the conversation in this turn.
  def answers?(agent)
    @passed_on || Crm::AiAgents::Media.readable_by(agent, Message.where(id: @message.id)).exists?
  end

  def with_people?
    @conversation.assignee_id.present? || @conversation.resolved? || @conversation.snoozed? ||
      CrmAiHandoff.paused_for?(@conversation)
  end

  # Only what this agent answers counts: the job of that message answers everything.
  def newer_customer_message?(agent)
    newer = @conversation.messages.incoming.where(private: false).where('messages.id > ?', @message.id)
    Crm::AiAgents::Media.readable_by(agent, newer).exists?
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
    return unanswered(agent, result) unless result.ok?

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

  # The provider did not answer, or the audio or photo could not be read.
  def unanswered(agent, result)
    if result.is_a?(Crm::AiAgents::Media::Problem)
      @run.failed(result.code)
      handoff(agent, result.handoff_reason, Crm::AiAgents.in_account_language(@conversation.account) { result.summary }, agent.handoff_message)
    else
      handoff(agent, 'ai_unavailable', (result.blocked_reason || result.error_code).to_s, nil)
    end
    nil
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

    CrmAiConversationAgent.assign!(@conversation, target, from: agent)
    Crm::AiAgents::TransferNote.add(@conversation, from: agent, to: target, summary: arguments['summary'])
    @run.transfer(agent, target)
    @passed_on = true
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
    Crm::AiAgents::Prompt.new(agent: agent, context: reading.context(agent), targets: targets(agent, transfers),
                              actions: Crm::AiAgents::Actions.new(agent: agent, conversation: @conversation))
  end

  def reading
    @reading ||= Crm::AiAgents::TurnReading.new(message: @message, run: @run)
  end
end
