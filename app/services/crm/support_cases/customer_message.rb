# Sends to the customer what the team answered in a case (SupportCaseEvent in
# 'pending'), as the AI agent in charge of the conversation. The AI writes the
# message outside any lock; the case lock then checks everything again and lets
# only one job go on, so a repeated job never sends twice.
# Without an AI answer nothing goes out: the raw text of the team may hold
# internal details, so the case goes back to the team.
class Crm::SupportCases::CustomerMessage
  MAX_TOKENS = 600
  TEMPERATURE = 0.3

  def initialize(event)
    @event = event
    @case = event.support_case
    @conversation = @case.conversation
  end

  def perform
    return unless @event.pending?
    # The message that announces a person is written already: the AI does nothing.
    return deliver if @event.escalation?

    Crm::AiAgents::RunRecorder.record(conversation: @conversation, kind: CrmAiRun::CASE_REPLY, source_id: @event.id, agent: agent) do |run|
      @run = run
      deliver
    end
  end

  private

  def deliver
    reason = block_reason
    text = @event.customer_text.presence || (write_message unless reason)
    return unless claim(text, reason)

    Crm::Outbound.enqueue(conversation: @conversation, content: text, source_type: Crm::SupportCases::OUTBOUND_SOURCE,
                          source_id: @event.id, sender: agent&.agent_bot)
    @run&.replied(agent)
    # Rows refused on the spot (account paused meanwhile) end here.
    Crm::SupportCases::DeliveryResult.new(@event).sync
  end

  # True for one caller only: whoever moves the step from pending to queued.
  # The bubbles are queued after the commit, so their jobs always find them.
  def claim(text, reason)
    @case.with_lock do
      unless @event.reload.pending?
        @run&.not_used('already_answered')
        next false
      end

      reason ||= block_reason || (Crm::SupportCases::AI_UNAVAILABLE if text.blank?)
      if reason
        record_block(reason)
        Crm::SupportCases::DeliveryResult.new(@event).not_sent!(reason)
        next false
      end
      @event.update!(customer_text: text, delivery_status: 'queued')
    end
  end

  # Without an AI answer the run already knows why (the provider error), or
  # the answer came empty.
  def record_block(reason)
    return if @run.nil?
    return @run.not_used(reason) if CrmAiRun::EXPECTED_SKIPS.include?(reason)

    @run.failed(reason == Crm::SupportCases::AI_UNAVAILABLE ? (@write_error || 'empty_reply') : reason)
  end

  # The message that announces a person ignores who has the conversation.
  def block_reason
    @conversation.reload
    return Crm::SupportCases.delivery_block(@conversation) unless @event.escalation?

    Crm::SendStop.blocked_reason(@conversation) || Crm::Outbound::Delivery.inbox_skip_reason(@conversation)
  end

  def agent
    @agent ||= CrmAiAgent.for_conversation(@conversation)
  end

  def write_message
    result = Crm::Ai::Client.new(account: @conversation.account, feature: 'agent', source: agent, conversation: @conversation,
                                 agent: agent)
                            .chat(messages: Crm::AiAgents::Transcript.call(@conversation), prompt: prompt, system: system_prompt,
                                  temperature: TEMPERATURE, max_tokens: MAX_TOKENS)
    @run&.model_call(agent, result)
    @write_error = (result.blocked_reason || result.error_code)&.to_s
    result.content.to_s.strip if result.ok?
  end

  def system_prompt
    parts = ["You are #{agent.name}, a customer service assistant talking to a customer. The team now answered a request you had " \
             'passed to them. Write the next message to the customer, in the customer language, short and polite.',
             'Use only what the team wrote: never add prices, deadlines, promises or facts. Leave out internal remarks, names of ' \
             'people of the team and words such as case, ticket or internal. Return only the text of the message.']
    parts << "## Instructions\n#{agent.instructions}" if agent.instructions.present?
    parts << Crm::Ai::CompanyFacts.new(@conversation.account).section
    parts.compact.join("\n\n")
  end

  # The team text goes in as data of this turn, apart from the customer words.
  def prompt
    goal = if @event.kind == SupportCaseEvent::ASK_CUSTOMER
             'The team needs something from the customer. Ask for it.'
           else
             'The team solved it. Tell the customer the answer.'
           end
    "[Message from the system, not from the customer]\n#{goal}\n\nRequest: #{@case.title}\n#{@case.details}\n\n" \
      "What the team wrote:\n#{@event.content}"
  end
end
