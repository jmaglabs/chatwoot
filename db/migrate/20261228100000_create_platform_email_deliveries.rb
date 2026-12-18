class CreatePlatformEmailDeliveries < ActiveRecord::Migration[8.0]
  def change
    create_table :platform_email_deliveries do |t|
      t.string :delivery_key, limit: 64, null: false
      t.string :kind, limit: 40, null: false
      t.integer :state, limit: 2, null: false
      t.text :recipients, null: false, default: ''
      t.bigint :account_id
      t.string :reason, limit: 40
      t.string :server_code, limit: 20
      t.string :smtp_source, limit: 20
      t.string :sender
      t.string :message_id
      t.integer :attempts, limit: 2, default: 1, null: false
      t.timestamps
      t.index :created_at
      t.index :delivery_key, unique: true
    end
  end
end
