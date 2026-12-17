# Sends one conversion event to Meta (MetaCapi::Sender). When Meta does not
# answer, answers 5xx or asks to slow down, the job tries again: 6 attempts in
# about one hour (1, 5, 10, 15 and 30 minutes apart). After that the row stays
# failed and retryable, and MetaCapi::RetryFailedJob keeps trying every hour
# while the event is younger than 6 days. A 4xx answer is final.
# The arguments are only the row id; nothing about the contact goes to the logs.
class MetaCapi::SendJob < ApplicationJob
  class TemporaryFailure < StandardError; end

  WAITS = [1, 5, 10, 15, 30].map(&:minutes).freeze

  queue_as :medium
  self.log_arguments = false

  retry_on TemporaryFailure, attempts: WAITS.size + 1, wait: ->(executions) { WAITS.fetch(executions - 1, WAITS.last) } do |_job, _error|
    # Out of attempts: the row is already failed and retryable; the hourly job takes it from here.
    nil
  end

  def perform(event_id)
    event = CrmConversionEvent.find_by(id: event_id)
    return if event.nil?

    outcome = MetaCapi::Sender.new(event).perform
    raise TemporaryFailure, "event #{event_id}" if outcome.retry
  end
end
