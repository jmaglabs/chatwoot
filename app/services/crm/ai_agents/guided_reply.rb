# The AI goes on with a conversation a person just gave back with guidance
# (Crm::AiAgents::Guidance): it writes the next message to the customer right
# away, without waiting for the customer to write again, following the
# guidance. One answer per guidance note (the note id is the source of the
# outbound rows, see Crm::AiAgents.answered?).
#
# Same rules as an answer to a customer message (Crm::AiAgents::Responder): the
# provider call runs outside the conversation lock and the answer is checked
# again inside it. Nothing goes out when a person took the conversation again,
# it was closed, the AI was turned off or the customer wrote meanwhile (the
# answer to that message already reads the guidance). When the AI cannot answer,
# the conversation goes back to the team, with an alert.
class Crm::AiAgents::GuidedReply
  TURN = '[Message from your team, not from the customer] Your team has just given this conversation back to you, with the ' \
         'guidance in "Guidance from your team". Write now the next message to the customer, following it and going on from ' \
         'where the conversation stopped: do not greet again and do not ask what the customer already said.'.freeze

  # The turn with the rules to write the message again from the guidance (Crm::AiAgents::GuidanceWriting).
  def self.turn(conversation)
    "#{TURN}\n\nHow to write it:\n#{Crm::AiAgents::GuidanceWriting.rules(conversation)}"
  end

  def initialize(note)
    @note = note
    @conversation = Conversation.find(note.conversation_id)
  end

  def perform
    return unless AccountModules.enabled?(@conversation.account, 'ai_agents')

    agent = CrmAiAgent.for_conversation(@conversation)
    return if agent.nil? || why_not(agent)

    Crm::AiAgents::RunRecorder.record(conversation: @conversation, kind: CrmAiRun::GUIDANCE, source_id: @note.id, agent: agent) do |run|
      @run = run
      answer(agent)
    end
  end

  private

  def answer(agent)
    result = ask(agent)
    calls = []
    @conversation.with_lock do
      @conversation.reload
      reason = why_not(agent)
      next @run.not_used(reason) if reason

      result = Crm::AiAgents::HandoffChoice.new(agent: agent, actions: @actions, customer_text: @customer_text).apply(result)
      calls = result.tool_calls if result.ok?
      handle(agent, result)
    end
    apply_actions(agent, calls) if calls.any?
  end

  def ask(agent)
    history = Crm::AiAgents::Transcript.call(@conversation)
    @customer_text = Crm::AiAgents::Prompt.recent_customer_text(history)
    context = Crm::Ai::Context.new(conversation: @conversation, agent: agent, query: @customer_text)
    @actions = Crm::AiAgents::Actions.new(agent: agent, conversation: @conversation)
    request = Crm::AiAgents::Prompt.new(agent: agent, context: context, actions: @actions,
                                        guidance: Crm::AiAgents::Guidance.texts(@conversation),
                                        human_away: Crm::AiAgents::HumanAway.prompt_for(@conversation),
                                        reviewed: Crm::AiAgents::UnwantedContact.reviewed(@conversation)).request(history)
    @run.context(agent, history, context)
    client(agent).chat(**request, prompt: self.class.turn(@conversation)).tap { |result| @run.model_call(agent, result) }
  end

  # Why this answer must not go out (any more), or nil.
  def why_not(agent)
    return 'already_answered' if Crm::AiAgents.answered?(@conversation, @note.id)

    reason = Crm::AiAgents.delivery_skip_reason(@conversation)
    return reason if reason
    return 'newer_message' if customer_wrote?

    'agent_changed' unless CrmAiAgent.for_conversation(@conversation)&.id == agent.id
  end

  # The customer wrote after the guidance: the answer to that message reads it.
  def customer_wrote?
    @conversation.messages.incoming.where(private: false).exists?(['messages.id > ?', @note.id])
  end

  def handle(agent, result)
    return handoff(agent, 'ai_unavailable', result.problem, nil) unless result.ok?

    call = result.tool_calls.find { |item| item[:name].to_s == Crm::AiAgents::HandoffTool.tool_name }
    if call
      arguments = call[:arguments].to_h.stringify_keys
      return handoff(agent, Crm::AiAgents::HandoffTool.normalize_reason(arguments['reason']), arguments['summary'],
                     Crm::AiAgents::HandoffTool.customer_message(agent, arguments['reason']), pending_question: arguments['question'])
    end

    reply(agent, result.content.to_s.strip, result.tool_calls)
  end

  def reply(agent, content, tool_calls)
    if content.blank?
      @run.failed('empty_reply')
      handoff(agent, 'ai_unavailable', 'empty_reply', nil)
    elsif Crm::AiAgents::PromiseCheck.promised?(content, tool_calls)
      handoff(agent, 'requested_by_ai', Crm::AiAgents::PromiseCheck.summary(@conversation.account), content, machine_written: true)
    else
      Crm::AiAgents.send_to_customer(agent: agent, conversation: @conversation, content: content, source_message_id: @note.id)
      @run.replied(agent)
    end
  end

  # details: pending_question:, machine_written: (see Crm::AiAgents::Handoff)
  def handoff(agent, reason, summary, customer_message, **details)
    Crm::AiAgents::Handoff.new(agent: agent, conversation: @conversation, reason: reason, summary: summary,
                               customer_message: customer_message, source_message: @note, **details).perform
    @run.handoff(agent, reason)
  end

  def apply_actions(agent, calls)
    @actions.apply(calls)
  ensure
    @run.actions(agent, @actions.results)
  end

  def client(agent)
    Crm::Ai::Client.new(account: @conversation.account, feature: 'agent', source: agent, conversation: @conversation, agent: agent)
  end
end
