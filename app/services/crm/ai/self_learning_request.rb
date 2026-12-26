# A request to the Curador de conhecimento to read the conversations of a period
# now (Central de IA or the card of the agent in Equipe de IA). One reading at a
# time per account: the run row (kind 'self_learning', detail on_demand) is saved
# when queued, so Uso da IA > Em segundo plano and the Central show it at once.
# The reading goes in batches, like the daily one (Crm::Ai::DailyReadingJob with
# Crm::Ai::SelfLearningPeriod), and answers in the Central when it ends.
#
# The run keeps what was asked: the period (since, until), the inboxes, what to
# do (only: 'learn' or 'evaluate'; none: both, see Crm::Ai::SelfLearningPeriod), how many
# conversations (requested) and the estimated cost, whose ceiling (cap_cents)
# stops the reading. When it also finds what is left to do (Crm::Ai::ReadingPlan), pending has
# the AI and how many conversations.
#
#   run = Crm::Ai::SelfLearningRequest.start!(account, targets, user: user)
module Crm::Ai::SelfLearningRequest
  class Busy < StandardError; end

  RUN_KIND = Crm::Ai::SelfLearning::FEATURE
  LEARN = 'learn'.freeze
  EVALUATE = 'evaluate'.freeze
  PARTS = [LEARN, EVALUATE].freeze

  module_function

  # The conversations to read: rating alone has its own (Crm::Ai::AuditTargets).
  def targets(account, only: nil, **)
    (only == EVALUATE ? Crm::Ai::AuditTargets : Crm::Ai::SelfLearningTargets).new(account, **)
  end

  # plan: the Crm::Ai::ReadingPlan when the reading also finds what is left to do.
  def start!(account, targets, user: nil, only: nil, plan: nil)
    CrmAiSetting.for(account).tap { |settings| settings.save! if settings.new_record? }.with_lock do
      raise Busy if running?(account)

      details = details(account, targets, user, only, plan&.estimate)
      next Crm::Ai::DailyReadingJob.start_period!(account, details) if plan.nil?

      start_with_pending!(account, details, plan)
    end
  end

  # Its conversations wait for this run (queued_run_id), so nothing else analyses them meanwhile.
  def start_with_pending!(account, details, plan)
    account.with_lock do
      raise Busy if Crm::Ai::PendingAnalysisRun.busy?(account)

      Crm::Ai::DailyReadingJob.start_period!(account, details.merge('pending' => plan.details)).tap do |run|
        Crm::Ai::PendingAnalysisRun.queue(account, run, plan.pending_ids)
      end
    end
  end

  def details(account, targets, user, only = nil, estimate = nil)
    range = targets.range
    estimate ||= Crm::Ai::SelfLearningEstimate.new(account, only: only, sample: targets.sample).payload(targets.size)
    { 'on_demand' => 1, 'requested' => targets.size, 'user_id' => user&.id, 'only' => only,
      'since' => range&.begin&.iso8601(6), 'until' => (range&.end || Time.current).iso8601(6), 'exclude_end' => (1 if range&.exclude_end?),
      'estimated_cents' => estimate[:total_cents], 'cap_cents' => estimate[:cap_cents], **inboxes(targets.inbox_ids) }.compact
  end

  def inboxes(ids)
    { 'inbox_id' => (ids.first if ids.one?), 'inbox_ids' => (ids if ids.many?) }
  end

  # A reading of the account still running (daily or on demand); one cut short is not.
  def running?(account)
    running(account).exists?
  end

  def running(account)
    CrmAiBackgroundRun.where(account_id: account.id, kind: RUN_KIND, status: 'running', updated_at: CrmAiBackgroundRun::STALE_AFTER.ago..)
  end

  # Cancels the reading a person asked for; what it read stays. Only the column is
  # written: the batch going on saves the run too, and stops before its next conversation
  # (Crm::Ai::SelfLearningPeriod).
  def cancel!(account)
    running(account).where("details ? 'on_demand'").update_all(skip_reason: CrmAiBackgroundRun::CANCELLED) # rubocop:disable Rails/SkipsModelValidations
  end

  # The latest reading asked by a person.
  def latest(account)
    CrmAiBackgroundRun.where(account_id: account.id, kind: RUN_KIND).where("details ? 'on_demand'").recent_first.first
  end

  # A run for the screens: how far it got, what it cost against the estimate and
  # why it stopped before the end (stopped, a code of CrmAiBackgroundRun#stopped_code).
  def run_json(run)
    return if run.nil?

    details = run.details.to_h
    { id: run.id, status: run.display_status, read: run.items_processed, created: run.items_created,
      requested: details['requested'].to_i, only: details['only'], skipped: details['skipped'].to_i, stopped: run.stopped_code,
      cost_cents: run.cost_cents&.to_f, estimated_cents: details['estimated_cents'], cap_cents: details['cap_cents'],
      started_at: run.started_at&.to_i, finished_at: run.finished_at&.to_i,
      cancelling: run.display_status == 'running' && run.cancelled?, pending: pending_json(details) }
  end

  # What the reading also looked for in the same calls (nil: it was not asked to).
  def pending_json(details)
    return if details['pending'].blank?

    { total: details['pending']['total'].to_i, analysed: details['pending_analysed'].to_i, failed: details['pending_failed'].to_i }
  end
end
