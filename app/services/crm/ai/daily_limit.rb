# The one limit of conversations of the Curador, Auditor e Treinador
# (CrmAiSetting#learning_daily_limit, "Leitura das conversas" on its card): it
# counts everything the AI reads by itself in a day, whatever it reads it for
# (learning, rating, or reviewing what an AI agent could not solve). nil: every
# conversation of the day.
#
#   Crm::Ai::DailyLimit.new(account, run: run).left # => 40, or nil with no limit
class Crm::Ai::DailyLimit
  # Only the latest review (Crm::Ai::InstructionCoach, once a day) counts, with
  # its tries (a review that failed runs again within minutes): whatever the
  # time of the reading, exactly one review comes before it.
  REVIEW_WINDOW = 24.hours
  REVIEW_TRIES = 1.hour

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

  # What the run already read: its AI calls, saved one by one, so a batch cut
  # short by a deploy counts too (items_processed is saved after the batch).
  # In the audit, what is saved without a call (a phone call without a
  # transcript) is not a reading.
  def read
    return 0 if @run.nil?

    read = @run.persisted? ? calls(background_run_id: @run.id) : 0
    @run.kind == Crm::Ai::DailyAudit::FEATURE ? read : [read, @run.items_processed].max
  end

  def reviewed
    since = (@run&.started_at || Time.current) - REVIEW_WINDOW
    reviews = CrmAiBackgroundRun.where(account_id: @account.id, kind: Crm::Ai::InstructionCoach::FEATURE)
    latest = reviews.where(started_at: since..).maximum(:started_at)
    return 0 if latest.nil?

    calls(background_run_id: reviews.where(started_at: (latest - REVIEW_TRIES)..).select(:id))
  end

  # Blocked calls (AI off, monthly limit, no key) read nothing. A recording is turned into text and then
  # read (Crm::Ai::CallText): it counts once, when it is read. Nor does the check of what goes into the
  # Cérebro alone (Crm::Ai::KnowledgeAutoSave) read a conversation.
  def calls(**filter)
    CrmAiUsage.where(account_id: @account.id, **filter).where.not(status: CrmAiUsage::BLOCKED_STATUSES)
              .where.not(feature: [Crm::Ai::Transcriber::FEATURE, Crm::Ai::KnowledgeAutoSave::FEATURE]).count
  end
end
