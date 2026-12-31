# One run of AI work that does not answer a customer, for Uso da IA > Em
# segundo plano: the daily reading of conversations for learnings
# ('self_learning'), the review of conversations the AI could not solve
# ('instruction_coach'), and later the daily audit and the web searches.
# Saves only counts, codes and totals; never customer text.
#
#   CrmAiBackgroundRun.track(account: account, kind: 'self_learning') do |run|
#     ... # AI calls here are linked to the run (Crm::Ai::Client)
#     run.items_processed = 42
#     run.items_created = 3
#   end
#
# A run queued by a person (Auditoria da IA > Conversas) is saved as running
# when queued, so the screen shows it at once; the job passes it as run:.
#
# The status is 'ok', 'error' (the block raised, or every AI call failed) or
# 'skipped' (skip! was called, or nothing was processed and no call was made).
class CrmAiBackgroundRun < ApplicationRecord
  STATUSES = %w[running ok error skipped].freeze
  KIND_FORMAT = /\A[a-z][a-z0-9_]{0,39}\z/
  CODE_FORMAT = /\A[a-z][a-z0-9_]{0,59}\z/
  # A running row not saved for this long was cut short (deploy, crash): shown as
  # error. A run in batches saves after each one, so a long one stays running.
  STALE_AFTER = 6.hours
  # Why a run ended early (stopped_code) and what it saved (error: its status; stop!: these details).
  STOPPED = {
    'unauthorized' => %w[stopped_unauthorized],
    'payment_required' => %w[stopped_payment_required],
    'no_answer' => %w[stopped_no_answer],
    'error' => [],
    'budget' => %w[stopped_over_budget stopped_blocked_budget],
    'disabled' => %w[stopped_disabled stopped_blocked_disabled],
    'provider' => %w[stopped_provider_missing stopped_blocked_provider],
    'cost_cap' => %w[stopped_cost_cap],
    'off' => %w[stopped_off],
    'daily_limit' => %w[stopped_daily_limit],
    'send_paused' => %w[stopped_send_paused],
    'network_disconnected' => %w[stopped_network_disconnected],
    'network_permission' => %w[stopped_network_permission],
    'network_limit' => %w[stopped_network_limit],
    'cancelled' => %w[stopped_cancelled]
  }.freeze
  # A run that read nothing and stopped for one of these failed: it was not skipped.
  FAILED = [*Crm::Ai::Errors::REFUSED, Crm::Ai::FailureStreak::REASON].freeze
  # The skip_reason of a reading a person cancelled while it runs.
  CANCELLED = 'cancelled'.freeze
  THREAD_KEY = :crm_ai_background_run_id

  belongs_to :account
  has_many :usages, class_name: 'CrmAiUsage', foreign_key: :background_run_id, inverse_of: false, dependent: nil

  validates :kind, format: { with: KIND_FORMAT }
  validates :status, inclusion: { in: STATUSES }
  validates :error_code, :skip_reason, format: { with: CODE_FORMAT }, allow_nil: true
  validates :items_processed, :items_created, numericality: { only_integer: true, greater_than_or_equal_to: 0 }

  scope :recent_first, -> { order(started_at: :desc, id: :desc) }

  # The run whose AI calls are being made now, in this thread (nil outside a run).
  def self.current_id
    Thread.current[THREAD_KEY]
  end

  def self.track(account:, kind:, run: nil)
    run ||= create!(account: account, kind: kind, status: 'running', started_at: Time.current)
    begin
      result = within(run) { yield run }
    rescue StandardError => e
      run.finish!(error: e)
      raise
    end
    run.finish!
    result
  end

  # The AI calls made in the block are linked to the run, which stays running
  # (a run in batches, finished by its last batch).
  def self.within(run)
    previous = Thread.current[THREAD_KEY]
    Thread.current[THREAD_KEY] = run.id
    yield
  ensure
    Thread.current[THREAD_KEY] = previous
  end

  def cancelled?
    skip_reason == CANCELLED
  end

  def skip!(reason)
    self.skip_reason = reason.to_s
  end

  # Stopped before the end, and why ('daily_limit', 'over_budget', ...): a run
  # that read nothing is a skipped run, except at a limit an administrator chose
  # and when no AI answered (an error, with its code).
  def stop!(reason)
    reason = reason.to_s.presence || 'blocked'
    skip!(reason) unless items_processed.positive? || reason == 'daily_limit' || FAILED.include?(reason)
    details.merge!('stopped' => 1, "stopped_#{reason}" => 1)
  end

  # The reason the screens show for a run that ended early (nil: it did all). An error that
  # did not stop the run is only 'error'; error_code has its code.
  def stopped_code
    code = STOPPED.find { |_code, keys| keys.intersect?(details.keys) }&.first
    display_status != 'error' || FAILED.include?(code) ? code : 'error'
  end

  # Detail counters (integers only), e.g. add_detail(:knowledge, 2).
  def add_detail(key, amount = 1)
    details[key.to_s] = details[key.to_s].to_i + amount.to_i
  end

  # Why an answer had no score, as a code and a count: never its text.
  def add_error_reason(reason)
    reasons = details['error_reasons'].to_h
    details['error_reasons'] = reasons.merge(reason.to_s => reasons[reason.to_s].to_i + 1)
  end

  # Conversations and calls the audit rated in this run (the others were only read).
  def rated_count
    details['conversations'].to_i + details['calls'].to_i
  end

  def finish!(error: nil)
    count_calls
    assign_attributes(finished_at: Time.current, status: final_status(error))
    self.error_code ||= error ? 'internal' : last_error_code
    save!
  end

  def duration_seconds
    return unless finished_at

    (finished_at - started_at).round
  end

  def display_status
    status == 'running' && (updated_at || started_at) < STALE_AFTER.ago ? 'error' : status
  end

  private

  # Blocked calls (AI off, monthly limit, no key) spend nothing and are not
  # counted as calls; a run they stopped before any work is a skipped run.
  def count_calls
    rows = usages.where.not(status: 'pending')
    blocked = rows.where(status: CrmAiUsage::BLOCKED_STATUSES)
    counted = rows.where.not(status: CrmAiUsage::BLOCKED_STATUSES)
    self.calls, self.failed_calls, self.input_tokens, self.output_tokens, self.cost_cents = counted.pick(
      Arel.sql('COUNT(*)'), Arel.sql("COUNT(*) FILTER (WHERE status = 'error')"),
      Arel.sql('COALESCE(SUM(input_tokens), 0)'), Arel.sql('COALESCE(SUM(output_tokens), 0)'), Arel.sql('COALESCE(SUM(cost_cents), 0)')
    )
    @blocked_code = blocked.order(id: :desc).pick(:status)
  end

  def final_status(error)
    return 'error' if error

    self.skip_reason ||= idle_reason
    return 'skipped' if skip_reason.present?

    calls.positive? && failed_calls == calls ? 'error' : 'ok'
  end

  # Nothing read and no call made: the AI was blocked, or there was nothing new.
  def idle_reason
    return unless items_processed.zero? && calls.zero?

    @blocked_code || 'nothing_new'
  end

  def last_error_code
    return unless status == 'error'

    usages.where(status: 'error').order(id: :desc).pick(:error_code)
  end
end
