# Keeps the trail of one turn of the AI (CrmAiRun) while it happens:
#
#   RunRecorder.record(conversation:, kind:, source_id:, agent:) do |run|
#     run.model_call(agent, result)
#     run.handoff(agent, 'customer_asked')
#   end
#
# The row is created before the provider call and saved at the end, so a worker
# that died leaves a run that never ended, and one told to stop in the middle
# (a deploy) saves it as interrupted. Tell the recorder what happened only after
# writing it: what comes next may fail. In between the trail only lives in
# memory: the turn writes inside the conversation lock, and a broken trail must
# not undo an answer. A failure to save it is logged and never reaches the turn.
class Crm::AiAgents::RunRecorder
  INTERNAL_ERROR = 'internal_error'.freeze

  def self.record(**)
    recorder = new(**)
    recorder.start
    ended = false
    yield(recorder).tap { ended = true }
  rescue StandardError
    ended = true
    recorder&.failed(INTERNAL_ERROR)
    raise
  ensure
    # Sidekiq stops a job with an exception that is not a StandardError.
    recorder&.failed(CrmAiRun::INTERRUPTED) unless ended
    recorder&.save
  end

  def initialize(conversation:, kind:, source_id:, agent: nil)
    @conversation = conversation
    @kind = kind
    @source_id = source_id
    @agent = agent
    @steps = []
    @outcome = 'not_sent'
    @usage = { input_tokens: 0, output_tokens: 0, cost_cents: 0 }
  end

  def start
    safely do
      @run = CrmAiRun.create!(account_id: @conversation.account_id, conversation: @conversation, crm_ai_agent: @agent,
                              kind: @kind, source_id: @source_id)
    end
  end

  # What the router chose (Crm::AiAgents::RouterTurn::Choice). A failure of its
  # call is not a problem of the turn: an agent answers anyway.
  def router(choice)
    @agent = choice.agent
    result = choice.classification
    step('router', router: choice.router.name, intent: choice.intent&.name, confidence: result&.confidence, agent: choice.agent.name,
                   reason: choice.reason, error: result&.error, **spent(result&.usage))
  end

  # Where the card went by the destination of the intent (Crm::AiAgents::RouterDestination).
  def destination(result, stage)
    step('destination', result: result, stage: stage) unless result == 'already'
  end

  # What the agent read before answering.
  def context(agent, history, ai_context)
    step('context', agent: agent.name, messages: history.size, articles: ai_context.knowledge_items.size, files: ai_context.files_count,
                    notes: ai_context.memories.size, conversations: ai_context.other_conversations.size,
                    company: ai_context.company_memories.size)
  end

  def model_call(agent, result)
    @agent = agent
    error = result.problem
    failed(error) if error
    step('model', agent: agent.name, error: error, **spent(result.usage))
  end

  # One audio of the customer turned into text.
  def audio(agent, result)
    step('audio', agent: agent.name, error: result.problem, **spent(result.usage))
  end

  # The answer read aloud (Respostas em áudio), or why it went in text (reason).
  def voice(agent, reason: nil, usage: nil, provider: nil)
    step('voice', agent: agent.name, reason: reason, provider: provider, **spent(usage))
  end

  def replied(agent)
    @agent = agent
    @outcome = 'replied'
    step('reply', agent: agent&.name)
  end

  def handoff(agent, reason)
    @agent = agent
    @outcome = 'handoff'
    step('handoff', agent: agent.name, reason: reason)
  end

  # A question to a colleague (Crm::AiAgents::Consultation): who, and what it cost. Never the texts.
  def consult(agent, colleague, usage, error)
    step('consult', agent: agent.name, to: colleague.name, error: error, **spent(usage))
  end

  def transfer(from, target)
    @agent = target
    step('transfer', agent: from.name, to: target.name)
  end

  # results: Crm::AiAgents::Actions#results.
  def actions(agent, results)
    results.each { |result| step('action', agent: agent.name, **result) }
  end

  # results: Crm::AiTools::Toolbox#results (tool name, mode, status, HTTP status and time; never the data).
  def tools(agent, results)
    results.each { |result| step('tool', agent: agent.name, **result) }
  end

  # The answer was not needed any more. A provider error no longer matters.
  def not_used(reason)
    @outcome = 'not_used'
    @problem = nil
    step('not_used', reason: reason)
  end

  # The agent was closed: it answers at the next opening.
  def out_of_hours(agent, notified)
    @agent = agent
    step('closed', agent: agent.name, notice: notified)
  end

  # The answer was not given and nobody else went on from here.
  def left_unanswered(reason)
    not_used(reason)
    @outcome = 'not_sent'
    failed(reason)
  end

  def failed(problem)
    @problem = problem
  end

  def save
    safely do
      @run&.update!(crm_ai_agent: @agent, outcome: @outcome, problem: @problem, steps: @steps, finished_at: Time.current, **@usage)
    end
  end

  private

  # Adds a call to the totals of the turn. Returns its details.
  def spent(usage)
    return {} if usage.nil?

    @usage.each_key { |key| @usage[key] += usage.public_send(key) }
    { provider: usage.provider, model: usage.model, input_tokens: usage.input_tokens, output_tokens: usage.output_tokens,
      cost_cents: usage.cost_cents.to_f, latency_ms: usage.latency_ms }
  end

  def step(type, **details)
    @steps << { type: type, **details.compact }
  end

  def safely
    yield
  rescue StandardError => e
    Rails.logger.warn("[CRM AI agents] run not recorded for conversation #{@conversation.id}: #{e.class}")
    nil
  end
end
