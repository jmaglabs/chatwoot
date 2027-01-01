# Answers the last customer message of a conversation with the AI agent in
# charge of it (CrmAiAgent.for_conversation: the one that answers first in the
# inbox, or the agent the conversation was passed to).
#
# It answers only when the inbox has a linked agent, no human is assigned and
# no handoff pauses the conversation, with no limit of answers: only spam and
# other robots go to the team (Crm::AiAgents::UnwantedContact, and before the
# model is called Crm::AiAgents::RobotGuard), and nothing is sent to them. A
# newer customer message wins (debounce), and the reply is unique per
# customer message (one Crm::Outbound source per customer message). Replies go
# through Crm::Outbound, so the inbox CrmSendGuard applies. The provider call
# runs outside the conversation lock; the answer re-checks everything inside it.
#
# In an inbox with a router (CrmAiRouter), the router first chooses the agent of
# each message (Crm::AiAgents::RouterTurn), once per message.
#
# An agent may ask a colleague one question while it writes, and still answers
# the customer itself (Crm::AiAgents::Consultation).
#
# An agent with routes may pass the conversation to one of its targets
# (transfer_to_agent): the target then answers the same customer message, up to
# MAX_TRANSFERS passes per message. The model text of a transfer never reaches
# the customer.
#
# Agents with action capabilities may also move the card, open a case or start
# and stop a follow-up in the same answer (Crm::AiAgents::Actions). A handoff for
# what the AI does not know becomes a case (Crm::AiAgents::HandoffChoice).
#
# An agent may also call the tools of other systems chosen in its "Ferramentas"
# (Crm::AiTools::Toolbox) while it writes. When one of them fails, or an action
# waits for the team, a person takes over.
#
# Besides its own instructions, every agent reads the contact memory and what it
# may read of the knowledge base (Crm::Ai::Context).
#
# An agent may also read the audios and see the photos of the customer (Crm::AiAgents::Media).
# When it cannot, a person takes over: the agent never guesses what is in them. It may
# answer with a voice message (Crm::AiAgents::VoiceReply), and send an image or a
# video it created (Crm::AiAgents::MediaCreation) when the administrator allowed it.
#
# An agent answers only the new conversations that pass its filters
# (Crm::AiAgents::EntryFilter) and only in its hours: out of them the message is
# answered at the next opening (Crm::AiAgents::OutOfHours).
#
# Each turn leaves its trail in a CrmAiRun (Crm::AiAgents::RunRecorder), and the
# people with the conversation open see live what the agent is doing
# (Crm::AiAgents::Activity: reading, using a tool, typing). The customer sees
# "typing…" on WhatsApp only when the inbox turned it on (Crm::AiAgents::CustomerTyping).
class Crm::AiAgents::Responder # rubocop:disable Metrics/ClassLength
  MAX_TRANSFERS = 2

  def initialize(message)
    @message = message
    @conversation = Conversation.find(message.conversation_id)
    @guard = Crm::AiAgents::TurnGuard.new(message, @conversation)
  end

  def perform
    return unless AccountModules.enabled?(@conversation.account, 'ai_agents')

    agent = @guard.agent
    return if agent.nil?

    Crm::AiAgents::RunRecorder.record(conversation: @conversation, kind: CrmAiRun::MESSAGE, source_id: @message.id, agent: agent) do |run|
      @run = run
      next @run.not_used('filtered') unless Crm::AiAgents::EntryFilter.new(agent, @conversation, @message).pass?

      robot = Crm::AiAgents::RobotGuard.for(@conversation, up_to_id: @message.id).signal
      next robot_handoff(agent, robot) if robot

      activity(agent).reading!
      agent = routed(agent)
      next if agent.nil?
      next Crm::AiAgents::OutOfHours.new(agent: agent, conversation: @conversation, message: @message, run: @run).perform unless agent.hours.open?

      answer(agent, 0)
    end
  ensure
    finish_activity
  end

  private

  # The agent the router of the inbox chose, or the same one without a router.
  # nil when nobody must answer any more.
  def routed(agent)
    turn = Crm::AiAgents::RouterTurn.new(@conversation)
    # The agent in charge hears the audio before the router sorts it. When it cannot, #answer says so.
    return agent if !turn.router? || reading.problem(agent) || outdated?(agent)

    choice = turn.choose(reading.history(agent))
    chosen = @conversation.with_lock do
      @conversation.reload
      @run.router(choice)
      current = @guard.agent
      next not_used(agent, nil) if current.nil?

      # Meanwhile the conversation got another agent, or the chosen one was turned off.
      current.id == agent.id && choice.agent.reload.enabled? ? hand_to(choice, turn) : current
    end
    take_card(chosen)
    chosen
  end

  # Before the agent answers, so it already sees the card where the intent put it.
  def take_card(chosen)
    stage = @destination
    @destination = nil
    return if chosen.nil? || stage.nil?

    destination = Crm::AiAgents::RouterDestination.new(@conversation, stage)
    @run.destination(destination.apply, destination.label)
  end

  def hand_to(choice, turn)
    turn.apply!(choice, @message.id)
    @destination = turn.destination(choice)
    @came_from = choice.from
    @guard.passed_on!
    choice.agent
  end

  def answer(agent, transfers)
    result = read_and_ask(agent, transfers)
    return if result.nil?

    # Read aloud before the lock, as the model call is (Respostas em áudio).
    voice = @voice = Crm::AiAgents::VoiceReply.new(agent: agent, conversation: @conversation, message: @message, run: @run).prepare(result)
    next_agent = nil
    action_calls = []
    @conversation.with_lock do
      @conversation.reload
      unless @guard.agent&.id == agent.id
        next_agent = replacement_for(agent, transfers)
        not_used(agent, next_agent)
        next
      end

      result = handoff_choice(agent).apply(result)
      action_calls = result.tool_calls if result.ok?
      next_agent = handle_result(agent, result, transfers)
    end
    discard_unsent(voice)
    # Card, case and follow-up writes run outside the conversation lock, only
    # when this answer was the one accounted.
    apply_actions(agent, action_calls) if action_calls.any?
    answer_next(next_agent, transfers) if next_agent
  end

  # Another agent takes the turn: it reads the conversation again first.
  def answer_next(agent, transfers)
    activity(agent).reading!
    answer(agent, transfers + 1)
  end

  # nil when the customer wrote again while an audio was transcribed: that message gets the answer.
  def read_and_ask(agent, transfers)
    problem = reading.problem(agent)
    return problem if problem
    return ask(agent, transfers) unless outdated?(agent)

    @run.not_used('newer_message')
    nil
  end

  # Transcribing takes time.
  def outdated?(agent)
    reading.took_time?(agent) && @guard.newer_message?(agent)
  end

  def ask(agent, transfers)
    history = reading.history(agent)
    @toolbox = Crm::AiTools::Toolbox.new(agent: agent, conversation: @conversation, source_id: @message.id, activity: activity(agent))
    request = prompt(agent, transfers).request(history)
    @run.context(agent, history, reading.context(agent))
    activity(agent).typing!
    customer_typing.start
    result = @toolbox.recording(@run) { client(agent).chat(**request).tap { |answer| @run.model_call(agent, answer) } }
    @toolbox.failure_of(result)
  end

  # A handoff for what the AI does not know becomes a case, unless the customer asked for a person.
  def handoff_choice(agent)
    Crm::AiAgents::HandoffChoice.new(agent: agent, actions: Crm::AiAgents::Actions.new(agent: agent, conversation: @conversation),
                                     customer_text: Crm::AiAgents::Prompt.recent_customer_text(reading.history(agent)))
  end

  def apply_actions(agent, calls)
    actions = Crm::AiAgents::Actions.new(agent: agent, conversation: @conversation)
    actions.apply(calls)
  ensure
    @run.actions(agent, actions.results)
  end

  # Another agent is in charge now, but it only goes on from here as a replacement.
  def not_used(agent, next_agent)
    reason = @guard.why_not(agent)
    reason == 'agent_changed' && next_agent.nil? ? @run.left_unanswered(reason) : @run.not_used(reason)
    nil
  end

  # The agent was turned off while it was writing: whoever answers here now takes the message.
  def replacement_for(agent, transfers)
    @guard.agent if transfers < MAX_TRANSFERS && !agent.reload.enabled?
  end

  # Another robot answers: the team is told why, and nothing goes to the contact.
  def robot_handoff(agent, robot)
    @conversation.with_lock do
      @conversation.reload
      next not_used(agent, nil) if @guard.agent.nil?

      handoff(agent, 'possible_bot', robot.summary(@conversation.account), nil)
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
      handoff(agent, reason, arguments['summary'], Crm::AiAgents::HandoffTool.customer_message(agent, arguments['reason']),
              pending_question: arguments['question'])
      return
    end

    call = tool_call(result, Crm::AiAgents::TransferTool.tool_name) if targets(agent, transfers).any?
    return transfer(agent, call[:arguments].to_h.stringify_keys, transfers) if call

    reply(agent, result.content, result.tool_calls)
  end

  # The provider did not answer, the audio or photo could not be read, or a tool of another system failed.
  def unanswered(agent, result)
    if result.respond_to?(:handoff_reason)
      @run.failed(result.code) if result.code
      message = result.respond_to?(:customer_message) ? result.customer_message(agent) : agent.handoff_message
      handoff(agent, result.handoff_reason, Crm::AiAgents.in_account_language(@conversation.account) { result.summary }, message)
    else
      handoff(agent, 'ai_unavailable', result.problem, nil)
    end
    nil
  end

  def reply(agent, content, tool_calls)
    if content.blank?
      @run.failed('empty_reply')
      handoff(agent, 'ai_unavailable', 'empty_reply', nil)
    elsif Crm::AiAgents::PromiseCheck.promised?(content, tool_calls)
      # It said a person comes, but called no tool: now one does, and the customer gets that same text.
      handoff(agent, 'requested_by_ai', Crm::AiAgents::PromiseCheck.summary(@conversation.account), content, machine_written: true)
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
    @guard.passed_on!
    target
  end

  # Agents this one may pass the message to: only the ones turned on.
  def targets(agent, transfers)
    transfers < MAX_TRANSFERS ? agent.route_targets.where(enabled: true).order(:id).to_a : []
  end

  # details: pending_question:, machine_written: (see Crm::AiAgents::Handoff)
  def handoff(agent, reason, summary, customer_message, **details)
    Crm::AiAgents::Handoff.new(agent: agent, conversation: @conversation, reason: reason, summary: summary,
                               customer_message: customer_message, source_message: @message, **details).perform
    @run.handoff(agent, reason)
  end

  # The image the agent created goes first; then the answer, as a voice message when it was read aloud, else in text.
  def deliver(agent, content)
    rows = created_images + Array(@voice&.deliver(content) ||
           Crm::AiAgents.send_to_customer(agent: agent, conversation: @conversation, content: content, source_message_id: @message.id))
    @run.replied(agent)
    @replied = true
    activity(agent).typing_until!(Array(rows).select(&:queued?).filter_map(&:scheduled_at).max)
  end

  def created_images
    @toolbox&.media&.deliver || []
  end

  # The audio read aloud and the image created for an answer that did not go out are thrown away.
  def discard_unsent(voice)
    voice.discard
    @toolbox&.media&.discard
  end

  def activity(agent)
    @activity ||= Crm::AiAgents::Activity.new(@conversation, agent)
    @activity.agent = agent
    @activity
  end

  # A reply that went out ends the customer's "typing…" by itself.
  def finish_activity
    @activity&.done!
    @customer_typing&.stop unless @replied
  end

  def customer_typing
    @customer_typing ||= Crm::AiAgents::CustomerTyping.new(@conversation)
  end

  def client(agent)
    Crm::Ai::Client.new(account: @conversation.account, feature: 'agent', source: agent, conversation: @conversation,
                        agent: agent)
  end

  def prompt(agent, transfers)
    Crm::AiAgents::Prompt.new(agent: agent, context: reading.context(agent), targets: targets(agent, transfers), came_from: @came_from&.name,
                              actions: Crm::AiAgents::Actions.new(agent: agent, conversation: @conversation), toolbox: @toolbox,
                              guidance: Crm::AiAgents::Guidance.texts(@conversation),
                              human_away: Crm::AiAgents::HumanAway.prompt_for(@conversation),
                              reviewed: Crm::AiAgents::UnwantedContact.reviewed(@conversation),
                              consultant: consultation.tool_for(agent))
  end

  # One for the whole customer message, so only one question is asked.
  def consultation
    @consultation ||= Crm::AiAgents::Consultation.new(account: @conversation.account, conversation: @conversation, run: @run)
  end

  def reading
    @reading ||= Crm::AiAgents::TurnReading.new(message: @message, run: @run)
  end
end
