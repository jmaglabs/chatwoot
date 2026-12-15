class CreateInboundWebhookAudit < ActiveRecord::Migration[8.0]
  def change
    create_table :inbound_webhook_deliveries do |t|
      t.string :provider, limit: 30, null: false
      t.integer :http_status, limit: 2
      t.string :error_type
      t.timestamps
      t.index :created_at
      t.index [:provider, :id]
    end

    create_table :inbound_webhook_jobs do |t|
      t.references :inbound_webhook_delivery, null: false, foreign_key: { on_delete: :cascade }
      t.string :job_id, null: false
      t.integer :state, limit: 2, default: 0, null: false
      t.string :error_type
      t.timestamps
      t.index :job_id, unique: true
    end
  end
end
