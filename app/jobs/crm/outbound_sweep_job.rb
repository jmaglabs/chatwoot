# Runs every minute (config/schedule.yml). Delivers queued bubbles whose time
# passed more than a minute ago, in case their scheduled Sidekiq job was lost.
# Delivery is idempotent, so a bubble that also has its own job is sent once.
class Crm::OutboundSweepJob < ApplicationJob
  queue_as :scheduled_jobs

  OVERDUE_AFTER = 1.minute
  BATCH_LIMIT = 500

  def perform
    CrmOutboundMessage.queued.not_held
                      .where(scheduled_at: ..OVERDUE_AFTER.ago)
                      .order(:scheduled_at, :id)
                      .limit(BATCH_LIMIT)
                      .pluck(:id)
                      .each { |id| Crm::OutboundDeliveryJob.perform_later(id) }
  end
end
