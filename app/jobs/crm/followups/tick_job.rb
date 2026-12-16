# Every minute: wakes the follow-up runs whose wait is over. Each run is moved
# by its own job, so one slow or broken run never holds the others.
class Crm::Followups::TickJob < ApplicationJob
  queue_as :scheduled_jobs

  BATCH_SIZE = 500

  def perform
    CrmFollowupRun.due.order(:wake_at, :id).limit(BATCH_SIZE).pluck(:id).each do |run_id|
      Crm::Followups::AdvanceJob.perform_later(run_id)
    end
  end
end
