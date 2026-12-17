# Runs every hour (config/schedule.yml) and keeps the outbox moving:
# 1. events too old for Meta (6 days and 20 hours) that were still waiting or
#    failing become expired;
# 2. pending or sending rows untouched for 30 minutes lost their job (a
#    restart, a full queue): they go back to the queue;
# 3. failed events that can be tried again and are younger than 6 days are
#    sent again, after the SendJob's own retries are over.
# At most BATCH rows of each kind per run.
class MetaCapi::RetryFailedJob < ApplicationJob
  BATCH = 1000
  # The SendJob retries for about one hour; wait a bit more before taking over.
  RETRY_AFTER = 70.minutes

  queue_as :low

  def perform
    expire_old_events
    requeue(CrmConversionEvent.stuck.sendable_age.order(:event_time).limit(BATCH))
    requeue(CrmConversionEvent.auto_retry.where(event_time: CrmConversionEvent::RETRY_LIMIT.ago..)
                              .where(updated_at: ...RETRY_AFTER.ago).order(:event_time).limit(BATCH))
  end

  private

  def expire_old_events
    CrmConversionEvent.where(status: %w[pending sending failed]).too_old
                      .update_all(status: 'expired', retryable: false, updated_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
  end

  def requeue(scope)
    scope.pluck(:id).each do |id|
      # A stuck "sending" row has to be claimable again; a failed one already is.
      CrmConversionEvent.where(id: id, status: 'sending').update_all(status: 'pending', updated_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
      MetaCapi::SendJob.perform_later(id)
    end
  end
end
