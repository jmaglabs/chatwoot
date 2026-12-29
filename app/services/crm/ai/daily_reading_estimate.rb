# The cost of the daily reading of the Curador e Auditor, for its card, in US
# dollar cents: how many conversations a day it reads (the average of the last
# 30 days, in the account's time zone: conversations with a reply of a person,
# once a day each; up to the daily limit, when there is one) times the cost of
# reading one (Crm::Ai::SelfLearningEstimate, from the text of those conversations). With the audit on, the
# calls it rates too, in what the limit has left (Crm::Ai::CallsEstimate). An estimate only.
# last_round is what the last daily round really cost: the last daily run of the
# Curador and of the audit, within a day of each other (also listed in Uso da
# IA), how many conversations they read, how many were rated and why they
# stopped early, if they did. With the audit on, one run does it all.
class Crm::Ai::DailyReadingEstimate
  DAYS = 30
  MONTH_DAYS = 30

  def initialize(account, settings = CrmAiSetting.for(account))
    @account = account
    @settings = settings
  end

  def payload
    average = average_per_day
    count = [average, @settings.learning_daily_limit].compact.min
    per_conversation = Crm::Ai::SelfLearningEstimate.new(@account, sample: sample).per_conversation_cents(count)
    calls = calls_per_day(count)
    daily = (per_conversation * (count + calls)) + (calls.positive? ? calls_estimate.audio_daily_cents : 0)
    { average_per_day: average, conversations_per_day: count, calls_per_day: calls, per_conversation_cents: per_conversation.round(4),
      daily_cents: daily.round(4), monthly_cents: (daily * MONTH_DAYS).round(2),
      last_round: last_round }
  end

  def average_per_day
    day = "DATE(messages.created_at AT TIME ZONE 'UTC' AT TIME ZONE #{Message.connection.quote(timezone)})"
    pairs = replies.joins(:conversation).where(conversations: { group_chat: false })
                   .select(Arel.sql("DISTINCT messages.conversation_id, #{day}"))
    (Message.unscoped.from(pairs, :pairs).count / DAYS.to_f).ceil
  end

  private

  # The conversations of the day come first.
  def calls_per_day(conversations)
    return 0 unless Crm::Ai::DailyRound.reads?(@account)

    limit = @settings.learning_daily_limit
    [calls_estimate.per_day, limit && (limit - conversations)].compact.min
  end

  def calls_estimate
    @calls_estimate ||= Crm::Ai::CallsEstimate.new(@account)
  end

  def replies
    rows = Crm::Ai::SelfLearning.human_replies(@account, imported: false).where(created_at: DAYS.days.ago..).unscope(:order)
    return rows unless Crm::Ai::DailyRound.reads?(@account)

    # The daily audit reads a conversation when it gets to one of the statuses it rates.
    rows.where(conversation_id: @account.conversations.where(status: CrmAiAuditSetting.for(@account).conversation_statuses).select(:id))
  end

  def sample
    Crm::Ai::ReadingSample.new(@account.conversations.where(group_chat: false, id: replies.select(:conversation_id))
                                       .reorder(last_activity_at: :desc, id: :desc))
  end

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
      reviews: round.sum(&:rated_count),
      finished_at: round.map(&:finished_at).max, stopped: stopped(round) }
  end

  # Why the round ended before the whole day was read (nil: it read it all).
  def stopped(round)
    codes = round.map(&:stopped_code)
    CrmAiBackgroundRun::STOPPED.keys.find { |code| codes.include?(code) }
  end

  def timezone
    ActiveSupport::TimeZone[Crm::Ai::Budget.timezone_for(@account)].tzinfo.name
  end
end
