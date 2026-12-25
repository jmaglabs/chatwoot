# The one limit of conversations of the Curador, Auditor e Treinador
# (CrmAiSetting#learning_daily_limit, "Leitura das conversas" on its card): it
# counts everything the AI reads by itself in a day, whatever it reads it for
# (learning, rating, or reviewing what an AI agent could not solve). nil: every
# conversation of the day.
#
#   Crm::Ai::DailyLimit.new(account, run: run).left # => 40, or nil with no limit
class Crm::Ai::DailyLimit
  # The review of the day (Crm::Ai::InstructionCoach) runs once a day, at the
  # same time: a shorter window never counts the one of the day before.
  REVIEW_WINDOW = 20.hours

  def initialize(account, run: nil)
    @account = account
    @run = run
  end

  def size
    return @size if defined?(@size)

    @size = CrmAiSetting.for(@account).learning_daily_limit
  end

  # How many conversations the run may still read (nil: all of them).
  def left
    size && [size - read - reviewed, 0].max
  end

  private

  # What the run already read. A run of the audit counts its AI calls: what it
  # saves without a call (a phone call without a transcript) is not a reading.
  def read
    return 0 if @run.nil?
    return @run.items_processed unless @run.kind == Crm::Ai::DailyAudit::FEATURE

    @run.persisted? ? calls(background_run_id: @run.id) : 0
  end

  def reviewed
    since = (@run&.started_at || Time.current) - REVIEW_WINDOW
    calls(feature: Crm::Ai::InstructionCoach::FEATURE, created_at: since..)
  end

  # Blocked calls (AI off, monthly limit, no key) read nothing.
  def calls(**filter)
    CrmAiUsage.where(account_id: @account.id, **filter).where.not(status: CrmAiUsage::BLOCKED_STATUSES).count
  end
end
