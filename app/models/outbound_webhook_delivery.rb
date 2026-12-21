# One row per webhook sent by Chatwoot; retries of the same delivery update the row.
# request_data keeps the last request sent and attempts_data the answer of the last attempts, secrets filtered.
# == Schema Information
#
# Table name: outbound_webhook_deliveries
#
#  id            :bigint           not null, primary key
#  attempts      :integer          default(1), not null
#  attempts_data :jsonb
#  duration_ms   :integer
#  error_type    :string
#  event         :string(80)
#  host          :string
#  http_status   :integer
#  kind          :string(30)       not null
#  request_data  :jsonb
#  state         :integer          default("delivered"), not null
#  created_at    :datetime         not null
#  updated_at    :datetime         not null
#  account_id    :bigint
#  delivery_id   :string(64)       not null
#
# Indexes
#
#  index_outbound_webhook_deliveries_on_created_at   (created_at)
#  index_outbound_webhook_deliveries_on_delivery_id  (delivery_id) UNIQUE
#  index_outbound_webhook_deliveries_on_kind_and_id  (kind,id)
#
class OutboundWebhookDelivery < ApplicationRecord
  enum :state, { delivered: 0, retrying: 1, failed: 2 }
end
