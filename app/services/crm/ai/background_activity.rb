# Uso da IA > Em segundo plano: the AI work of an account that does not answer
# a customer, newest first. Two kinds of rows:
#   - one per CrmAiBackgroundRun (daily learning, review of what the AI could
#     not solve, later the daily audit and the web searches);
#   - one per day and feature for the AI calls made one at a time outside a
#     run (classifying conversations and follow-up replies, reply suggestions
#     for the team, the setup assistant, tests), summed from crm_ai_usages.
# Customer replies (features agent, router, faq_answer, audio_transcription)
# are in the Execuções tab and never here. Only counts and codes; no text.
#
#   Crm::Ai::BackgroundActivity.new(account, kind: 'self_learning', date: '2026-12-20').rows
class Crm::Ai::BackgroundActivity
  GROUPED_FEATURES = %w[conversation_classifier classify_reply reply_suggestion setup_assistant test self_learning
                        instruction_coach pending_analysis google_review_reply contact_memory
                        evaluation_coach].freeze
  PERIODS = [1, 7, 30, 90].freeze
  DEFAULT_DAYS = 7
  KINDS_LOOKBACK = 90.days
  MAX_RUNS = 200
  DATE_FORMAT = /\A\d{4}-\d{2}-\d{2}\z/

  def initialize(account, kind: nil, date: nil, days: nil, now: Time.current)
    @account = account
    @kind = kind.presence
    @date = parse_date(date)
    @days = PERIODS.include?(days.to_i) ? days.to_i : DEFAULT_DAYS
    @now = now
  end

  def rows
    (run_rows + grouped_rows).sort_by { |row| [row[:started_at], row[:key]] }.reverse
  end

  # Kinds seen recently, for the filter (the run kinds and grouped features).
  def kinds
    since = @now - KINDS_LOOKBACK
    runs = CrmAiBackgroundRun.where(account_id: @account.id, started_at: since..).distinct.pluck(:kind)
    (runs + loose_usages.where(created_at: since..).distinct.pluck(:feature)).uniq.sort
  end

  def timezone
    @timezone ||= Crm::Ai::Budget.timezone_for(@account)
  end

  private

  def zone
    ActiveSupport::TimeZone[timezone]
  end

  def parse_date(value)
    return unless DATE_FORMAT.match?(value.to_s)

    Date.iso8601(value.to_s)
  rescue Date::Error
    nil
  end

  def range
    return zone.local(@date.year, @date.month, @date.day).all_day if @date

    (@now - @days.days)..@now
  end

  def runs
    rows = CrmAiBackgroundRun.where(account_id: @account.id, started_at: range)
    rows = rows.where(kind: @kind) if @kind
    rows.recent_first.limit(MAX_RUNS)
  end

  def run_rows
    list = runs.to_a
    causes = causes_of(list)
    list.map do |run|
      { key: "run-#{run.id}", grouped: false, kind: run.kind, status: run.display_status,
        started_at: run.started_at,
        items_processed: run.items_processed, items_created: run.items_created, calls: run.calls,
        failed_calls: run.failed_calls, input_tokens: run.input_tokens, output_tokens: run.output_tokens,
        cost_cents: run.cost_cents.to_f,
        details: run.details.slice(*run.details.keys.first(10)), without_score: without_score(run) }.merge(outcome(run, causes))
    end
  end

  # Why the run did nothing, failed or stopped, how many conversations the AI did not answer and the main reason.
  def outcome(run, causes)
    { finished_at: run.finished_at, duration_seconds: run.duration_seconds, error_code: run.error_code, skip_reason: run.skip_reason,
      stopped: run.stopped_code, failed: run.details['failed'].to_i, failure_code: causes[run.id] }
  end

  # run id => the most common error of its AI calls.
  def causes_of(list)
    CrmAiUsage.where(background_run_id: list.select { |run| run.failed_calls.positive? }.map(&:id), status: 'error')
              .where.not(error_code: nil).group(:background_run_id, :error_code).count
              .sort_by(&:last).to_h { |(run_id, code), _count| [run_id, code] }
  end

  # AI calls made outside any run.
  def loose_usages
    CrmAiUsage.where(account_id: @account.id, background_run_id: nil, feature: GROUPED_FEATURES)
              .where.not(status: 'pending')
  end

  def grouped_rows
    scope = loose_usages.where(created_at: range)
    scope = scope.where(feature: @kind) if @kind
    scope.where.not(status: CrmAiUsage::BLOCKED_STATUSES).group(:feature, day_sql).pluck(:feature, day_sql, *totals_sql)
         .map { |values| grouped_row(*values) }
  end

  # Conversations the run read or found without a score, and why ({} when it does not rate).
  def without_score(run)
    run.details.slice('no_customer', 'not_applicable', 'errors', 'error_reasons')
  end

  def day_sql
    tz = ActiveRecord::Base.connection.quote(zone.tzinfo.identifier)
    Arel.sql("DATE((crm_ai_usages.created_at AT TIME ZONE 'UTC') AT TIME ZONE #{tz})")
  end

  def totals_sql
    ['COUNT(*)', "COUNT(*) FILTER (WHERE status = 'error')", 'SUM(input_tokens)', 'SUM(output_tokens)', 'SUM(cost_cents)',
     'MIN(created_at)', 'MAX(created_at)'].map { |sql| Arel.sql(sql) }
  end

  def grouped_row(feature, day, calls, failed, input, output, cost, first, last) # rubocop:disable Metrics/ParameterLists
    { key: "calls-#{feature}-#{day.iso8601}", grouped: true, kind: feature, day: day.iso8601,
      status: failed == calls ? 'error' : 'ok', started_at: first, finished_at: last, duration_seconds: nil,
      items_processed: calls, items_created: 0, calls: calls, failed_calls: failed, input_tokens: input.to_i,
      output_tokens: output.to_i, cost_cents: cost.to_f, error_code: nil, skip_reason: nil, details: {} }
  end
end
