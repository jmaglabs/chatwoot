# A request to the Curador de conhecimento to read conversations now (Central de
# IA or the card of the agent in Equipe de IA). One reading at a time per account:
# the run row (kind 'self_learning', detail on_demand) is saved when queued, so
# Uso da IA > Em segundo plano and the Central show it at once; the job reads the
# conversations (Crm::Ai::SelfLearningRequestJob) and answers in the Central.
#
#   run = Crm::Ai::SelfLearningRequest.start!(account, targets.ids, user: user)
module Crm::Ai::SelfLearningRequest
  class Busy < StandardError; end

  RUN_KIND = Crm::Ai::SelfLearning::FEATURE
  # A short wait, so the answer of the Central is saved before the reading ends.
  START_DELAY = 5.seconds

  module_function

  def start!(account, ids, user: nil)
    run = nil
    CrmAiSetting.for(account).tap { |settings| settings.save! if settings.new_record? }.with_lock do
      raise Busy if running?(account)

      run = CrmAiBackgroundRun.create!(account: account, kind: RUN_KIND, status: 'running', started_at: Time.current,
                                       details: { 'on_demand' => 1, 'requested' => ids.size, 'user_id' => user&.id }.compact)
    end
    Crm::Ai::SelfLearningRequestJob.set(wait: START_DELAY).perform_later(account.id, run.id, ids)
    run
  end

  # A reading of the account still running (daily or on demand); one cut short is not.
  def running?(account)
    running(account).exists?
  end

  def running(account)
    CrmAiBackgroundRun.where(account_id: account.id, kind: RUN_KIND, status: 'running', started_at: CrmAiBackgroundRun::STALE_AFTER.ago..)
  end

  # The latest reading asked by a person.
  def latest(account)
    CrmAiBackgroundRun.where(account_id: account.id, kind: RUN_KIND).where("details ? 'on_demand'").recent_first.first
  end

  # { id, status, read, created, requested, started_at, finished_at } of a run, for the screens.
  def run_json(run)
    return if run.nil?

    { id: run.id, status: run.display_status, read: run.items_processed, created: run.items_created,
      requested: run.details.to_h['requested'].to_i, stopped: run.skip_reason, cost_cents: run.cost_cents&.to_f,
      started_at: run.started_at&.to_i, finished_at: run.finished_at&.to_i }
  end
end
