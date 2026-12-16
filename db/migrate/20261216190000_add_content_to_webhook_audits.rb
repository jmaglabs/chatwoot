# Raw content of each audited webhook (secrets already filtered), kept for the same 30 days as the rows.
class AddContentToWebhookAudits < ActiveRecord::Migration[8.0]
  def change
    add_column :inbound_webhook_deliveries, :request_data, :jsonb
    add_column :inbound_webhook_deliveries, :response_data, :jsonb
    add_column :outbound_webhook_deliveries, :request_data, :jsonb
    add_column :outbound_webhook_deliveries, :attempts_data, :jsonb
  end
end
