class Webhooks::OpenbotDeliveryJob < ApplicationJob
  self.log_arguments = false
  queue_as :medium

  # Deliveries of webhooks with a secret pasted by the user (OpenBot routines or any other receiver).
  # OpenBot asks for a retry with 503 and on timeouts; about 16 minutes of attempts in total.
  retry_on Webhooks::OpenbotDelivery::RetryableError, wait: :polynomially_longer, attempts: 6 do |job, error|
    webhook_id, payload, delivery_id = job.arguments
    OutboundWebhooks::Audit.give_up(delivery_id)
    event = payload.is_a?(Hash) ? (payload[:event] || payload['event']) : nil
    Rails.logger.warn("[Signed webhook] webhook=#{webhook_id} delivery=#{delivery_id} event=#{event} gave up after retries: #{error.message}")
  end

  def perform(webhook_id, payload, delivery_id, occurred_at)
    webhook = Webhook.find_by(id: webhook_id)
    return unless webhook&.signed_by_user? && webhook.secret.present?

    Webhooks::OpenbotDelivery.new(webhook, payload, delivery_id: delivery_id, occurred_at: occurred_at).perform
  end
end
