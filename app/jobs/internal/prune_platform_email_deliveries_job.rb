class Internal::PrunePlatformEmailDeliveriesJob < ApplicationJob
  RETENTION = 30.days

  queue_as :scheduled_jobs

  def perform
    PlatformEmailDelivery.where(created_at: ...RETENTION.ago).in_batches(of: 1000).delete_all
  end
end
