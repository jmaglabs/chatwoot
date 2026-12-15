class InboundWebhookDelivery < ApplicationRecord
  has_many :inbound_webhook_jobs, inverse_of: :inbound_webhook_delivery, dependent: :delete_all

  def audit_status
    return :receiving unless http_status
    return :failed if http_status >= 500
    return :rejected unless (200..299).cover?(http_status)

    job_status
  end

  def audit_error_type
    error_type.presence || inbound_webhook_jobs.find { |job| job.error_type.present? }&.error_type
  end

  private

  def job_status
    states = inbound_webhook_jobs.map(&:state).uniq
    return :responded if states.empty?
    return :failed if states.include?('failed')
    return :ignored if states == ['ignored']
    return :processed if (states - %w[processed ignored]).empty?
    return :processing if states.include?('processing')

    :queued
  end
end
