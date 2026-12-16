# One row per webhook sent by Chatwoot; retries of the same delivery update the row.
# No payload is stored: only the event name, the account, the destination host and the outcome.
class OutboundWebhookDelivery < ApplicationRecord
  enum :state, { delivered: 0, retrying: 1, failed: 2 }
end
