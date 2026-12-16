# Runs daily (config/schedule.yml). Removes finished queue rows (sent,
# cancelled, failed, skipped) older than 30 days. Waiting rows are kept.
class Crm::OutboundCleanupJob < ApplicationJob
  queue_as :purgable

  KEEP_FOR = 30.days

  def perform
    CrmOutboundMessage.where.not(status: :queued)
                      .where(created_at: ...KEEP_FOR.ago)
                      .in_batches(of: 1000)
                      .delete_all
  end
end
