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
class Crm::Ai::DailyRound
  STEP = 'step'.freeze
  LEARNING = 'learning'.freeze

  # The audit reads for the account every day, so the Curador does not read apart.
  def self.reads?(account)
    setting = CrmAiAuditSetting.for(account)
    setting.persisted? && setting.enabled?
  end

  def initialize(account, date:, now: Time.current)
    @account = account
    @date = date
    @now = now
    @more = false
  end

  def perform(run:, batch: nil)
    @run = run
    @run.details[STEP] = LEARNING if learns? && audit.idle?
    return learn(batch) if @run.details[STEP] == LEARNING

    audit.perform(run: @run, batch: batch)
    @more = audit.more?
    return if @more || audit.stopped? || !learns?

    @run.details[STEP] = LEARNING
    @more = true
  end

  # After a batch: whether the round still has something to read.
  def more?
    @more
  end

  private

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
    @audit ||= Crm::Ai::DailyAudit.new(@account, date: @date, now: @now)
  end
end
