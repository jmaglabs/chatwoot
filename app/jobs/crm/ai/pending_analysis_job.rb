# Reads the conversations queued for a run of Crm::Ai::PendingAnalysisRun, a
# few at a time and one after the other, then queues itself again after a
# pause, so a big run never takes the AI provider or Sidekiq for long. A
# provider that asks to slow down (rate_limited) gets a longer pause and the
# conversation is read again later. Stops when nothing is left, when the run
# was cancelled, or when the AI is blocked for the account (AI off, monthly
# limit, no key, or a key the provider refuses) or the run reached its ceiling: then what is
# still queued is left as it was.
#
#   Crm::Ai::PendingAnalysisJob.perform_later(run.id, 'anthropic', 'claude-haiku-4-5', admin.id)
class Crm::Ai::PendingAnalysisJob < ApplicationJob
  queue_as :low

  BATCH = 10
  PAUSE = 5.seconds
  SLOW_DOWN = 60.seconds
  MAX_SLOW_DOWNS = 30

  def perform(run_id, provider, model, user_id = nil)
    run = CrmAiBackgroundRun.find_by(id: run_id, kind: Crm::Ai::PendingAnalysisRun::KIND, status: 'running')
    return if run.nil?
    return Crm::Ai::PendingAnalysisRun.stop!(run, 'disabled') unless AccountModules.enabled?(run.account, 'ai_agents')

    rows = CrmAiConversationAnalysis.where(queued_run_id: run.id).order(:id).limit(BATCH).includes(conversation: :account).to_a
    return Crm::Ai::PendingAnalysisRun.stop!(run) if rows.empty?

    choice = Crm::Ai::AccountProvider.new(run.account, provider: provider, model: model)
    outcome, reason = analyse(run, rows, choice, User.find_by(id: user_id))
    continue(run, outcome, reason, [run_id, provider, model, user_id])
  rescue StandardError => e
    # An unexpected error ends the run as an error at once, instead of leaving
    # it running (and blocking a new one) until it goes stale.
    fail_run(run, e)
    raise
  end

  private

  def fail_run(run, error)
    return if run.nil?

    run.reload
    Crm::Ai::PendingAnalysisRun.stop!(run, error: error) if run.status == 'running'
  rescue StandardError
    nil
  end

  def analyse(run, rows, choice, user)
    counts = Hash.new(0)
    outcome = nil
    with_run(run) do
      rows.each do |row|
        outcome = analyse_one(run, row, choice, user, counts)
        break if outcome
      end
    end
    save_counts(run, counts)
    outcome
  end

  # nil, [:blocked, reason] (stop the run) or [:slow_down].
  def analyse_one(run, row, choice, user, counts)
    return [:blocked, 'cost_cap'] if over_cap?(run)

    result = Crm::Ai::PendingAnalysis.new(row.conversation, provider: choice, user: user).perform
    return [:blocked, result.blocked_reason.to_s] if result.blocked?

    # Every other call would be refused too.
    return [:blocked, result.error_code.to_s] if result.refused?

    if result.error_code.to_s == 'rate_limited'
      # Read again later, in this run.
      CrmAiConversationAnalysis.where(id: row.id).update_all(queued_run_id: run.id) # rubocop:disable Rails/SkipsModelValidations
      counts['slow_downs'] += 1
      return [:slow_down]
    end

    counts['processed'] += 1
    counts[result.ok? && row.reload.error_code.nil? ? 'analysed' : 'failed'] += 1
    nil
  end

  def over_cap?(run)
    cap = run.details['cap_cents'].to_f
    cap.positive? && run.usages.sum(:cost_cents).to_f >= cap
  end

  def with_run(run)
    previous = Thread.current[CrmAiBackgroundRun::THREAD_KEY]
    Thread.current[CrmAiBackgroundRun::THREAD_KEY] = run.id
    yield
  ensure
    Thread.current[CrmAiBackgroundRun::THREAD_KEY] = previous
  end

  # Under a lock: a cancel may come at the same time.
  def save_counts(run, counts)
    CrmAiBackgroundRun.transaction do
      run.lock!
      run.items_processed += counts['processed']
      %w[analysed failed slow_downs].each { |key| run.add_detail(key, counts[key]) if counts[key].positive? }
      run.save!
    end
  end

  def continue(run, outcome, reason, args)
    return unless run.status == 'running'
    return Crm::Ai::PendingAnalysisRun.stop!(run, reason.presence || 'blocked') if outcome == :blocked
    return Crm::Ai::PendingAnalysisRun.stop!(run, 'rate_limited') if run.details['slow_downs'].to_i > MAX_SLOW_DOWNS

    self.class.set(wait: outcome == :slow_down ? SLOW_DOWN : PAUSE).perform_later(*args)
  end
end
