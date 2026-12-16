class CreateOutboundWebhookDeliveries < ActiveRecord::Migration[8.0]
  def change
    create_table :outbound_webhook_deliveries do |t|
      t.string :delivery_id, limit: 64, null: false
      t.string :kind, limit: 30, null: false
      t.string :event, limit: 80
      t.bigint :account_id
      t.string :host
      t.integer :state, limit: 2, default: 0, null: false
      t.integer :http_status, limit: 2
      t.string :error_type
      t.integer :attempts, limit: 2, default: 1, null: false
      t.integer :duration_ms
      t.timestamps
      t.index :created_at
      t.index :delivery_id, unique: true
      t.index [:kind, :id]
    end
  end
end
