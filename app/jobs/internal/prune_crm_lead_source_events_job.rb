class Internal::PruneCrmLeadSourceEventsJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform
    CrmLeadSourceEvent.where(created_at: ...CrmLeadSourceEvent::RETENTION.ago).limit(10_000).in_batches(of: 1000).delete_all
  end
end
