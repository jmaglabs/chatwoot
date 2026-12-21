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
# == Schema Information
#
# Table name: crm_ai_background_runs
#
#  id              :bigint           not null, primary key
#  calls           :integer          default(0), not null
#  cost_cents      :decimal(14, 6)   default(0.0), not null
#  details         :jsonb            not null
#  error_code      :string(60)
#  failed_calls    :integer          default(0), not null
#  finished_at     :datetime
#  input_tokens    :integer          default(0), not null
#  items_created   :integer          default(0), not null
#  items_processed :integer          default(0), not null
#  kind            :string(40)       not null
#  output_tokens   :integer          default(0), not null
#  skip_reason     :string(60)
#  started_at      :datetime         not null
#  status          :string(20)       default("running"), not null
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  account_id      :bigint           not null
#
# Indexes
#
#  index_crm_ai_background_runs_on_account_kind_started  (account_id,kind,started_at)
#  index_crm_ai_background_runs_on_account_started       (account_id,started_at)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#
class CrmAiBackgroundRun < ApplicationRecord
  STATUSES = %w[running ok error skipped].freeze
  KIND_FORMAT = /\A[a-z][a-z0-9_]{0,39}\z/
  CODE_FORMAT = /\A[a-z][a-z0-9_]{0,59}\z/
  # A running row older than this was cut short (deploy, crash): shown as error.
  STALE_AFTER = 6.hours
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
    previous = Thread.current[THREAD_KEY]
    Thread.current[THREAD_KEY] = run.id
    begin
      result = yield run
    rescue StandardError => e
      run.finish!(error: e)
      raise
    ensure
      Thread.current[THREAD_KEY] = previous
    end
    run.finish!
    result
  end

  def skip!(reason)
    self.skip_reason = reason.to_s
  end

  # Detail counters (integers only), e.g. add_detail(:knowledge, 2).
  def add_detail(key, amount = 1)
    details[key.to_s] = details[key.to_s].to_i + amount.to_i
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
    status == 'running' && started_at < STALE_AFTER.ago ? 'error' : status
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
