# == Schema Information
#
# Table name: inbound_webhook_deliveries
#
#  id            :bigint           not null, primary key
#  error_type    :string
#  http_status   :integer
#  provider      :string(30)       not null
#  request_data  :jsonb
#  response_data :jsonb
#  created_at    :datetime         not null
#  updated_at    :datetime         not null
#
# Indexes
#
#  index_inbound_webhook_deliveries_on_created_at       (created_at)
#  index_inbound_webhook_deliveries_on_provider_and_id  (provider,id)
#
class InboundWebhookDelivery < ApplicationRecord
  has_many :inbound_webhook_jobs, inverse_of: :inbound_webhook_delivery, dependent: :delete_all

  def audit_status
    return :receiving unless http_status
    return :failed if http_status >= 500
    return :rejected unless (200..299).cover?(http_status)
    return :ignored if InboundWebhooks::Reason::IGNORED.include?(error_type)

    job_status
  end

  def audit_error_type
    error_type.presence || inbound_webhook_jobs.find { |job| job.error_type.present? }&.error_type
  end

  # A code of InboundWebhooks::Reason, or nil when the webhook was accepted or failed with an error.
  def audit_reason
    return error_type if InboundWebhooks::Reason::ALL.include?(error_type)

    InboundWebhooks::Reason.infer(provider, http_status) if audit_error_type.blank?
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
