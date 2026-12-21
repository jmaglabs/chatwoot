# One row per webhook sent by Chatwoot; retries of the same delivery update the row.
# request_data keeps the last request sent and attempts_data the answer of the last attempts, secrets filtered.
class OutboundWebhookDelivery < ApplicationRecord
  enum :state, { delivered: 0, retrying: 1, failed: 2 }
end
