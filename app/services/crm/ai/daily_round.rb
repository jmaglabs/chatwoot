# The daily reading of an account with the audit on (kind 'daily_audit'): one
# round, at the time of the audit, with one limit (Crm::Ai::DailyLimit).
#   1. Crm::Ai::DailyAudit rates the day; the same call also learns from the
#      conversations the Curador still has to read.
#   2. With "Aprender" on once a day, Crm::Ai::SelfLearning reads what is left
#      to learn (the inboxes or people the audit does not rate), within what is
#      left of the limit.
# Without criteria, or with the audit turned off meanwhile, it only learns.
# The step is kept in the run, so the next batch goes on from it
# (Crm::Ai::DailyReadingJob).
#
# A day the audit could not finish (no credit, no AI answered, an error) is
# rated by the round of the next day, after its own day and within the same limit, for up to
# LEFT_FOR: the run keeps the days to rate (DAYS) and the ones left (LEFT). A day
# cut by what an administrator chose (daily or monthly limit, AI off) is not left for later,
# unless the AI was not answering when the daily limit came.
class Crm::Ai::DailyRound
  STEP = 'step'.freeze
  LEARNING = 'learning'.freeze
  DAYS = 'days'.freeze
  LEFT = 'days_left'.freeze
  LEFT_FOR = 7.days
  LIMIT_REACHED = 'stopped_daily_limit'.freeze
  # A round out of the monthly limit, or turned off by an administrator, leaves nothing for the next one.
  FINAL = %w[stopped_audit_off stopped_no_criteria
             stopped_over_budget stopped_blocked_budget stopped_disabled stopped_blocked_disabled].freeze

  # The audit reads for the account every day, so the Curador does not read apart.
  def self.reads?(account)
    setting = CrmAiAuditSetting.for(account)
    setting.persisted? && setting.enabled?
  end

  # The days a new round rates: its own, then the ones the last round left.
  def self.days(account, date)
    last = CrmAiBackgroundRun.where(account_id: account.id, kind: Crm::Ai::DailyAudit::FEATURE).where("details ? 'daily'").recent_first.first
    [date.iso8601, *left_by(last).select { |day| ((date - LEFT_FOR)...date).cover?(Date.iso8601(day)) }.uniq]
  end

  # The daily limit ends the day of the round, except when its last conversations had no answer;
  # the days it had from before still wait.
  def self.left_by(run)
    details = run&.details.to_h
    return [] if FINAL.intersect?(details.keys)

    days = [*details[DAYS]]
    days -= [details['date']] if details.key?(LIMIT_REACHED) && Crm::Ai::FailureStreak.new(run).none?
    [*details[LEFT], *days]
  end
  private_class_method :left_by

  def initialize(account, date:, now: Time.current)
    @account = account
    @date = date
    @now = now
    @more = false
  end

  def perform(run:, batch: nil)
    @run = run
    @run.details[DAYS] ||= [@date.iso8601]
    start_learning if learns? && audit.idle?
    @run.details[STEP] == LEARNING ? learn(batch) : rate(batch)
  end

  # After a batch: whether the round still has something to read.
  def more?
    @more
  end

  private

  def rate(batch)
    audit.perform(run: @run, batch: batch)
    @more = audit.more?
    return if @more || audit.stopped?

    @more = next_day || learns?
    start_learning unless @run.details[DAYS].any?
  end

  # The day is rated: whether there is another one. A day whose last conversations
  # the AI did not answer is left for the next round.
  def next_day
    done = @run.details[DAYS].shift
    @run.details[LEFT] = [*@run.details[LEFT], done] if Crm::Ai::FailureStreak.new(@run).any? || calls_unheard?(done)
    @run.details.reject! { |key, _id| key.start_with?('after_') }
    @run.details[DAYS].any?
  end

  # The key refused the recordings of the calls of this day.
  def calls_unheard?(day)
    @run.details[Crm::Ai::DailyAuditCalls::AUDIO_REFUSED] == day
  end

  # Nothing else to rate in this round.
  def start_learning
    @run.details[DAYS] = []
    @run.details[STEP] = LEARNING
  end

  # Learning turned off, or left for when a person asks, meanwhile: the round ends.
  def learn(batch)
    return unless learns?

    reader = Crm::Ai::SelfLearning.new(@account, now: @now)
    reader.perform(run: @run, batch: batch)
    @more = reader.more?
  end

  def learns?
    CrmAiSetting.for(@account).daily_learning?
  end

  def audit
    @audit ||= Crm::Ai::DailyAudit.new(@account, date: Date.iso8601(@run.details[DAYS].first || @date.iso8601), now: @now)
  end
end
