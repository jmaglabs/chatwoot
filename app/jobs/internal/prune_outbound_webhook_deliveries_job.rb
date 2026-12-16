class Internal::PruneOutboundWebhookDeliveriesJob < ApplicationJob
  RETENTION = 30.days

  queue_as :scheduled_jobs

  def perform
    OutboundWebhookDelivery.where(created_at: ...RETENTION.ago).limit(50_000).in_batches(of: 1000).delete_all
  end
end
