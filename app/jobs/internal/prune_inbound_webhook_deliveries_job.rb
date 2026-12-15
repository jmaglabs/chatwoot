class Internal::PruneInboundWebhookDeliveriesJob < ApplicationJob
  RETENTION = 30.days

  queue_as :scheduled_jobs

  def perform
    InboundWebhookDelivery.where(created_at: ...RETENTION.ago).limit(10_000).in_batches(of: 1000).delete_all
  end
end
