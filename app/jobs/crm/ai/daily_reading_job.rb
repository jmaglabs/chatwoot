# One batch of a reading of the Curador e Auditor: the daily round that rates
# and learns (Crm::Ai::DailyRound, kind 'daily_audit'), the daily reading of the
# Curador with the audit off (Crm::Ai::SelfLearning, kind 'self_learning') or a period a person asked for
# (Crm::Ai::SelfLearningPeriod, detail on_demand). Reads BATCH conversations,
# saves the counts and queues itself again after a pause until all is read,
# so "Todas as conversas do dia" has no fixed ceiling and a day with thousands
# of conversations never holds the AI provider or Sidekiq for long.
#
# A deploy restarts Sidekiq and drops the queued batch: Crm::Ai::DailyAuditJob
# (every 15 minutes) calls resume_stalled, which queues it again for a run that
# stopped moving. The batch goes on from where it was: what was read is
# remembered (CrmAiLearningRead, CrmAiAuditReview), so nothing is read twice in
# a day. Each queue of a run has its chain number: an older chain that wakes up
# late stops at once instead of reading the same conversations twice. The
# readings of an account never go at the same time: the later one waits for
# the first, so a conversation read by one is skipped by the other.
#
#   run = Crm::Ai::DailyReadingJob.start!(account, 'daily_audit', date: Date.yesterday)
class Crm::Ai::DailyReadingJob < ApplicationJob
  queue_as :low

  BATCH = 10
  PAUSE = 5.seconds
  WAIT = 1.minute
  # A short wait, so the answer of the Central is saved before the reading ends.
  START_DELAY = 5.seconds
  # A run whose last batch is older than this lost its chain.
  STALLED_AFTER = 30.minutes
  # Older runs are left as they are (shown as cut short).
  RESUME_WITHIN = 2.days
  KINDS = %w[self_learning daily_audit].freeze

  def self.start!(account, kind, date: nil)
    details = { 'daily' => 1, 'chain' => 1, 'until' => Time.current.iso8601(6), 'date' => date&.iso8601,
                'days' => date && Crm::Ai::DailyRound.days(account, date) }.compact
    run = CrmAiBackgroundRun.create!(account: account, kind: kind, status: 'running', started_at: Time.current, details: details)
    perform_later(run.id, 1)
    run
  end

  # The reading of a period, with what was asked (Crm::Ai::SelfLearningRequest).
  def self.start_period!(account, details)
    run = CrmAiBackgroundRun.create!(account: account, kind: Crm::Ai::SelfLearning::FEATURE, status: 'running', started_at: Time.current,
                                     details: details.merge('chain' => 1))
    set(wait: START_DELAY).perform_later(run.id, 1)
    run
  end

  # A daily reading of this kind still going for the account.
  def self.running?(account, kind)
    runs.where("details ? 'daily'").exists?(account_id: account.id, kind: kind)
  end

  def self.resume_stalled
    runs.where(updated_at: ...STALLED_AFTER.ago).find_each do |run|
      chain = run.details['chain'].to_i + 1
      run.update!(details: run.details.merge('chain' => chain))
      perform_later(run.id, chain)
    end
  end

  # The readings in batches still going (updated after each one).
  def self.runs
    CrmAiBackgroundRun.where(kind: KINDS, status: 'running', updated_at: RESUME_WITHIN.ago..).where("details ? 'chain'")
  end

  def perform(run_id, chain = 1)
    run = self.class.runs.find_by(id: run_id)
    return if run.nil? || run.details['chain'].to_i != chain
    return stop(run) unless AccountModules.enabled?(run.account, 'ai_agents')
    return later(run, chain, WAIT) if waits?(run)

    more = CrmAiBackgroundRun.within(run) { read(run) }
    more ? later(run, chain, PAUSE) : finish(run)
  rescue StandardError => e
    fail_run(run, e)
    raise
  end

  private

  # Saves the run (its counts, and the time that shows it is still going) and queues the next batch.
  def later(run, chain, wait)
    run.update!(updated_at: Time.current)
    self.class.set(wait: wait).perform_later(run.id, chain)
  end

  # Ends the run; a period a person asked for is answered in the Central, and what it
  # had to find of what is left to do, and did not, goes on apart.
  def finish(run, error: nil)
    CrmAiBackgroundRun.transaction do
      run.finish!(error: error)
      Crm::Ai::PendingAnalysisRun.take_over!(run) if on_demand?(run)
    end
    Crm::AiTeam::Curator::Report.new(run).deliver if on_demand?(run)
  end

  def on_demand?(run)
    run.details['on_demand'].present?
  end

  # Another reading of the account started first.
  def waits?(run)
    return false if run.cancelled?

    self.class.runs.where(account_id: run.account_id).where.not(id: run.id).exists?(['started_at < ?', run.started_at])
  end

  def read(run)
    reader = reader_for(run)
    reader.perform(run: run, batch: BATCH)
    reader.more?
  end

  def reader_for(run)
    return Crm::Ai::SelfLearningPeriod.new(run) if on_demand?(run)

    now = Time.zone.parse(run.details['until'])
    return Crm::Ai::SelfLearning.new(run.account, now: now) if run.kind == Crm::Ai::SelfLearning::FEATURE

    Crm::Ai::DailyRound.new(run.account, date: Date.iso8601(run.details['date']), now: now)
  end

  def stop(run)
    run.skip!('disabled')
    finish(run)
  end

  # An unexpected error ends the run as an error at once.
  def fail_run(run, error)
    return if run.nil?

    run.reload
    finish(run, error: error) if run.status == 'running'
  rescue StandardError
    nil
  end
end
