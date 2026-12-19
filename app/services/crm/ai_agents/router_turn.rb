# The router of an inbox (CrmAiRouter) in one customer message: which agent
# answers it and why.
#
#   turn = RouterTurn.new(conversation)
#   turn.router?                    # false: the inbox has no router turned on
#   choice = turn.choose(history)   # calls the model, outside the conversation lock
#   turn.apply!(choice, message_id) # inside the lock
#
# reason:
#   chosen          the conversation had no agent yet
#   switched        another subject, with enough confidence: the agent changes
#   kept            same agent
#   low_confidence, no_intent, agent_off, failed
#                   the agent of the conversation stays, or the fallback agent takes it
#   passed          an agent passed the conversation on purpose: nothing is asked to the model
class Crm::AiAgents::RouterTurn
  # from: the agent that had the conversation, only when it changes.
  Choice = Data.define(:router, :agent, :from, :reason, :intent, :classification)

  def initialize(conversation)
    @conversation = conversation
    @router = CrmAiRouter.for_inbox(conversation.inbox)
  end

  def router?
    @router.present? && @router.enabled?
  end

  # history: as in Crm::AiAgents::Transcript.
  def choose(history)
    return choice(current, 'passed') if current && row.passed_on_purpose
    # Only a photo, or an audio without speech: there is nothing to sort.
    return choice(current || @router.entry_agent, 'no_intent') if history.last.fetch(:said, history.last[:content]).blank?

    decide(Crm::AiAgents::RouterClassifier.new(@router, conversation: @conversation).call(history))
  end

  def apply!(choice, message_id)
    @new_intent = new_intent?(choice)
    assign(choice)
    return if choice.from.nil?

    Crm::AiAgents.add_note(choice.agent, @conversation, 'crm_ai_routers.note',
                           router: @router.name, from: choice.from.name, to: choice.agent.name, intent: choice.intent.name)
    return if @router.switch_message.blank?

    Crm::Outbound.enqueue(conversation: @conversation, content: @router.switch_message, source_type: Crm::AiAgents::ROUTER_SOURCE,
                          source_id: message_id, sender: choice.agent.agent_bot)
  end

  # The stage the card goes to (CrmAiRouterIntent#destination_stage), only after
  # #apply! and when the router has just chosen this intent: a card a person
  # moved afterwards is not moved again at every message.
  def destination(choice)
    choice.intent&.destination_stage if @new_intent
  end

  private

  def row
    @row ||= CrmAiConversationAgent.find_by(conversation_id: @conversation.id)
  end

  # The agent of the conversation, while it can still answer here.
  def current
    return @current if defined?(@current)

    agent = row && CrmAiAgent.for_conversation(@conversation)
    @current = agent if agent && agent.id == row.crm_ai_agent_id
  end

  def decide(classification)
    doubt = doubt_about(classification)
    return choice(current || @router.entry_agent, doubt, classification: classification) if doubt

    agent = classification.intent.crm_ai_agent
    return choice(agent, current ? 'kept' : 'chosen', classification: classification) if current.nil? || current.id == agent.id

    choice(agent, 'switched', from: current, classification: classification)
  end

  def doubt_about(classification)
    return 'failed' if classification.error
    return 'no_intent' if classification.intent.nil?
    return 'low_confidence' if classification.confidence < @router.min_confidence

    'agent_off' unless classification.intent.crm_ai_agent.enabled?
  end

  def choice(agent, reason, from: nil, classification: nil)
    Choice.new(router: @router, agent: agent, from: from, reason: reason, intent: classification&.intent, classification: classification)
  end

  def new_intent?(choice)
    %w[chosen kept switched].include?(choice.reason) && choice.intent.present? && row&.crm_ai_router_intent_id != choice.intent.id
  end

  # In doubt the row of the agent that stays is not touched.
  def assign(choice)
    sure = %w[chosen kept switched].include?(choice.reason)
    return if !sure && current

    CrmAiConversationAgent.assign!(@conversation, choice.agent, from: choice.from, intent: (choice.intent if sure))
  end
end
