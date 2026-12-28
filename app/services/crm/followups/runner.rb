# Moves a follow-up run through its flow, one step after the other, until it
# has to wait (a `wait` step or a `classify_reply` waiting for the customer) or
# the flow ends. Every step leaves a row in the run's timeline.
#
# Safety:
# - every pass holds the run's row lock, so two workers never move the same run;
# - each pass is one transaction: if anything raises, nothing of that pass is
#   kept (queued messages included) and the job can safely run again;
# - the run only touches its own conversation, and actions only look up records
#   of the run's account.
#
# Messages go out through Crm::Outbound (inbox brakes and bubble size) with no
# sender, like Chatwoot automations, so the flow works with or without a bot.
class Crm::Followups::Runner
  include Crm::Followups::Holding
  include Crm::Followups::StepExecutors

  SOURCE_TYPE = 'followup'.freeze
  MAX_STEPS_PER_PASS = 200
  # Customers often send a reply in several bubbles: the bubbles right after a
  # classified reply belong to it and do not stop the run.
  REPLY_BURST_WINDOW = 2.minutes

  attr_reader :run

  def initialize(run)
    @run = run
    @after_commit = []
  end

  # Starts or wakes the run. Does nothing when the run already ended or is
  # waiting for a later time (so duplicate jobs are harmless). A paused run
  # only moves again when someone resumes it.
  def advance!(now: Time.current)
    locked(now) do
      next if !run.active? || run.paused?
      next if run.waiting? && run.wake_at.present? && run.wake_at > now
      next unless runnable?

      process
    end
  end

  # A customer message arrived in the run's conversation.
  # A step in mode "ai" reads the reply with AI before taking the row lock, so
  # the lock is never held during the provider call.
  # use_ai: false on job retries, so one customer reply costs at most one AI call.
  # paused: true when the account's Follow-ups module is off. The reply still
  # counts (it stops the run or is classified by keywords, with no AI call), but
  # nothing is sent: the run waits and goes on when the module is back on.
  # A run paused by a person does the same, but the reply is read as always.
  def handle_reply!(message, now: Time.current, use_ai: true, paused: false)
    ai_reading = reading_for(message, use_ai: use_ai, paused: paused)
    locked(now) do
      next unless reply_for_run?(message)

      step = run.current_step
      if awaiting_reply_at?(step, message)
        classify_reply(step, message, ai_reading)
        go_on_after_reply(paused: paused)
      elsif stop_for_reply?(message)
        finish(:cancelled, 'customer_replied')
      end
    end
  end

  # Ends an active run and cancels its messages still in the queue.
  def cancel!(reason, now: Time.current)
    locked(now) do
      next unless run.active?

      finish(:cancelled, reason)
    end
  end

  # Marks the run as failed (used when a job gave up after its retries).
  def fail!(reason, now: Time.current)
    locked(now) do
      next unless run.active?

      finish(:failed, reason)
    end
  end

  private

  # Everything a pass changes is done "by the flow" (Current.executed_by), also
  # in the commit callbacks, so listeners know the flow did it.
  def locked(now, &)
    @now = now
    previous = Current.executed_by
    Current.executed_by = run.flow
    result = run.with_lock(&)
    @after_commit.each(&:call)
    result
  ensure
    Current.executed_by = previous
    @after_commit = []
  end

  def graph
    @graph ||= run.flow.graph
  end

  def conversation
    run.conversation
  end

  # A run never continues on a switched-off flow or a conversation outside the
  # flow's account.
  def runnable?
    return finish(:cancelled, 'flow_deactivated') && false unless run.flow.active?
    return finish(:failed, 'account_mismatch') && false unless conversation.account_id == run.account_id && run.flow.account_id == run.account_id

    wanted_contact?
  end

  # A message would only feed the spam or the other robot.
  def wanted_contact? = !CrmAiHandoff.suspected?(conversation, since: run.created_at) || (finish(:cancelled, 'unwanted_contact') && false)

  def process
    run.status = :running
    MAX_STEPS_PER_PASS.times do
      step_id = run.cursor_step_id
      return finish(:completed, 'flow_finished') if step_id.blank?

      step = graph.find(step_id)
      return finish(:failed, 'step_removed') if step.nil?

      outcome, value, reason = execute(step)
      case outcome
      when :next then move_to(graph.next_after(step_id))
      when :goto then move_to(value)
      when :wait then return wait_until(value)
      when :finish then return finish(value, reason)
      end
    end
    finish(:failed, 'too_many_steps')
  end

  def classify_reply(step, message, ai_reading = nil)
    category, detail = classify(step, message, ai_reading)
    branch = category || 'other'
    label = Array(step['categories']).find { |item| item.is_a?(Hash) && item['key'] == category }&.dig('label')
    record(step, 'reply_classified', category: branch, label: label, mode: step['mode'], message_id: message.id, **detail)
    run.state = run.state.except('pending_step_id', 'awaiting_reply_since')
                   .merge('classified_at' => @now.iso8601, 'last_category' => branch)
    run.status = :running
    move_to(graph.branch_entry(step['id'], branch))
  end

  # Mode "ai" uses the AI reading when it worked; when AI is off, out of budget
  # or failed, the step keywords (optional in this mode) decide, else "other".
  def classify(step, message, ai_reading)
    keywords = -> { Crm::Followups::KeywordClassifier.classify(message.content, step['categories']) }
    return [keywords.call, {}] unless step['mode'] == 'ai'

    outcome = ai_reading[:outcome] if ai_reading && ai_reading[:step_id] == step['id']
    outcome ||= unread_outcome(ai_reading)
    return [outcome.category, { ai: 'ok' }] if outcome.ok?

    [keywords.call, { ai: outcome.status, ai_reason: outcome.reason, fallback: 'keywords' }]
  end

  def unread_outcome(ai_reading)
    skipped = ai_reading&.dig(:skipped)
    return Crm::Followups::AiClassifier::Outcome.new(status: 'skipped', reason: ai_reading[:reason] || 'retry') if skipped

    Crm::Followups::AiClassifier::Outcome.new(status: 'error', reason: 'not_read')
  end

  def reading_for(message, use_ai:, paused:)
    return { skipped: true, reason: 'module_off' } if paused
    return { skipped: true } unless use_ai

    read_with_ai(message)
  end

  def read_with_ai(message)
    step = run.current_step
    return unless step.is_a?(Hash) && step['mode'] == 'ai'
    return unless reply_for_run?(message) && awaiting_reply_at?(step, message)

    { step_id: step['id'], outcome: Crm::Followups::AiClassifier.new(run: run, step: step, message: message).perform }
  end

  def awaiting_reply_at?(step, message)
    return false unless run.waiting? && step.is_a?(Hash) && step['type'] == 'classify_reply' && pending?(step)

    since = run.state_value('awaiting_reply_since')
    since.blank? || message.created_at >= Time.zone.parse(since)
  end

  def reply_for_run?(message)
    run.active? && message.conversation_id == run.conversation_id && message.created_at >= run.created_at
  end

  def stop_for_reply?(message)
    run.flow.stop_on_reply && !reply_burst?(message)
  end

  def reply_burst?(message)
    classified_at = run.state_value('classified_at')
    classified_at.present? && message.created_at <= Time.zone.parse(classified_at) + REPLY_BURST_WINDOW
  end

  def pending?(step)
    run.state_value('pending_step_id') == step['id']
  end

  def mark_pending(step, extra = {})
    run.state = run.state.except('awaiting_reply_since').merge('pending_step_id' => step['id']).merge(extra)
  end

  def move_to(step_id)
    run.cursor = { 'step_id' => step_id }
    run.state = run.state.except('pending_step_id', 'awaiting_reply_since')
  end

  def wait_until(time)
    run.status = :waiting
    run.wake_at = time
    run.save!
  end

  # A queued final message is still cancellable. TickJob will recheck it
  # without executing the send step again (the cursor is already past it).
  def finish(status, reason)
    if status == :completed
      rows = CrmOutboundMessage.where(account_id: run.account_id, source_type: SOURCE_TYPE, source_id: run.id)
      return wait_until(@now + 1.minute) if rows.queued.exists?
      return finish(:cancelled, 'delivery_stopped') if rows.where.not(status: :sent).exists?
    end

    run.assign_attributes(status: status, end_reason: reason, ended_at: @now, wake_at: nil, paused_at: nil,
                          state: run.state.except('pending_step_id', 'awaiting_reply_since'))
    record(nil, status.to_s, reason: reason)
    run.save!
    after_finish(status)
    true
  end

  def after_finish(status)
    run_id = run.id
    @after_commit << -> { Crm::Outbound.cancel(source_type: SOURCE_TYPE, source_id: run_id) } unless status.to_s == 'completed'
    return unless status.to_s == 'completed' && !customer_replied?

    target = conversation
    @after_commit << -> { Crm::Funnels::EventRouter.call(event: 'followup_no_reply', conversation: target) }
  end

  def customer_replied?
    conversation.messages.incoming.where(private: false).exists?(['created_at >= ?', run.created_at])
  end

  def record(step, kind, detail = {})
    run.events.create!(account_id: run.account_id, step_id: step&.dig('id'), kind: kind, detail: detail, created_at: @now)
  end
end
