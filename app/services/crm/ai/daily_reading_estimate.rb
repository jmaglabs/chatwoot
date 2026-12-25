# The cost of the daily reading of the Curador e Auditor, for its card, in US
# dollar cents: how many conversations a day it reads (the average of the last
# 30 days, in the account's time zone: conversations with a reply of a person,
# once a day each; up to the daily limit, when there is one) times the cost of
# reading one (Crm::Ai::SelfLearningEstimate). An estimate only.
# last_round is what the last daily round really cost: the last daily run of the
# Curador and of the audit, within a day of each other (also listed in Uso da
# IA), how many conversations they read and why they stopped early, if they did.
class Crm::Ai::DailyReadingEstimate
  DAYS = 30
  MONTH_DAYS = 30
  # The code the card shows and what a stopped run saved (CrmAiBackgroundRun#stop!).
  STOPPED = {
    'budget' => %w[stopped_over_budget stopped_blocked_budget],
    'disabled' => %w[stopped_disabled stopped_blocked_disabled],
    'provider' => %w[stopped_provider_missing stopped_blocked_provider],
    'daily_limit' => %w[stopped_daily_limit]
  }.freeze

  def initialize(account, settings = CrmAiSetting.for(account))
    @account = account
    @settings = settings
  end

  def payload
    average = average_per_day
    count = [average, @settings.learning_daily_limit].compact.min
    per_conversation = Crm::Ai::SelfLearningEstimate.new(@account).per_conversation_cents
    { average_per_day: average, conversations_per_day: count, per_conversation_cents: per_conversation.round(4),
      daily_cents: (per_conversation * count).round(4), monthly_cents: (per_conversation * count * MONTH_DAYS).round(2),
      last_round: last_round }
  end

  def average_per_day
    day = "DATE(messages.created_at AT TIME ZONE 'UTC' AT TIME ZONE #{Message.connection.quote(timezone)})"
    pairs = Crm::Ai::SelfLearning.human_replies(@account, imported: false)
                                 .joins(:conversation).where(conversations: { group_chat: false })
                                 .where(created_at: DAYS.days.ago..).unscope(:order)
                                 .select(Arel.sql("DISTINCT messages.conversation_id, #{day}"))
    (Message.unscoped.from(pairs, :pairs).count / DAYS.to_f).ceil
  end

  private

  def last_round
    runs = CrmAiBackgroundRun.where(account_id: @account.id).where.not(finished_at: nil).where("details ? 'daily'").recent_first
    round = Crm::Ai::DailyReadingJob::KINDS.filter_map { |kind| runs.find_by(kind: kind) }
    latest = round.map(&:started_at).max
    return if latest.nil?

    round_json(round.select { |run| run.started_at > latest - 1.day })
  end

  # conversations: each one once, though both runs may have read it.
  def round_json(round)
    read = CrmAiUsage.where(account_id: @account.id, background_run_id: round.map(&:id), status: 'ok')
    { cost_cents: round.sum { |run| run.cost_cents.to_f }.round(4), conversations: read.distinct.count(:conversation_id),
      reviews: round.select { |run| run.kind == Crm::Ai::DailyAudit::FEATURE }.sum(&:items_processed),
      finished_at: round.map(&:finished_at).max, stopped: stopped(round) }
  end

  # Why the round ended before the whole day was read (nil: it read it all).
  def stopped(round)
    return 'error' if round.any? { |run| run.status == 'error' }

    details = round.flat_map { |run| run.details.keys }
    STOPPED.find { |_code, keys| keys.intersect?(details) }&.first
  end

  def timezone
    ActiveSupport::TimeZone[Crm::Ai::Budget.timezone_for(@account)].tzinfo.name
  end
end
