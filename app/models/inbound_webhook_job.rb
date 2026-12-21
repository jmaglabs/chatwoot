class InboundWebhookJob < ApplicationRecord
  belongs_to :inbound_webhook_delivery, inverse_of: :inbound_webhook_jobs

  enum :state, { queued: 0, processing: 1, processed: 2, failed: 3, ignored: 4 }
end
