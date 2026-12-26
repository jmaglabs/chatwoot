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
# stops the reading.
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

  def start!(account, targets, user: nil, only: nil)
    CrmAiSetting.for(account).tap { |settings| settings.save! if settings.new_record? }.with_lock do
      raise Busy if running?(account)

      Crm::Ai::DailyReadingJob.start_period!(account, details(account, targets, user, only))
    end
  end

  def details(account, targets, user, only = nil)
    range = targets.range
    estimate = Crm::Ai::SelfLearningEstimate.new(account, only: only, sample: targets.sample).payload(targets.size)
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
      started_at: run.started_at&.to_i, finished_at: run.finished_at&.to_i }
  end
end
