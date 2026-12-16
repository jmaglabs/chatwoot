class CreateCrmSendGuards < ActiveRecord::Migration[8.0]
  def change
    create_send_guards
    create_outbound_messages
  end

  private

  def create_send_guards
    create_table :crm_send_guards do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }
      t.references :inbox, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.boolean :enabled, null: false, default: false
      t.integer :min_interval_seconds, null: false, default: 0
      t.integer :random_delay_min_seconds, null: false, default: 0
      t.integer :random_delay_max_seconds, null: false, default: 0
      t.string :window_start, limit: 5
      t.string :window_end, limit: 5
      t.integer :window_days, array: true, null: false, default: [0, 1, 2, 3, 4, 5, 6]
      t.string :timezone
      t.integer :hourly_cap
      t.integer :daily_cap
      t.integer :max_bubble_chars
      t.timestamps
    end
  end

  def create_outbound_messages
    create_table :crm_outbound_messages do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }
      t.references :inbox, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :conversation, null: false, foreign_key: { on_delete: :cascade }
      t.references :sender, polymorphic: true, index: false
      t.text :content, null: false
      t.integer :bubble_index, null: false, default: 0
      t.string :source_type, limit: 30, null: false
      t.bigint :source_id
      t.integer :status, null: false, default: 0
      t.datetime :scheduled_at, null: false
      t.datetime :sent_at
      t.references :message, foreign_key: { on_delete: :nullify }
      t.string :error_code, limit: 60
      t.timestamps

      t.index [:inbox_id, :status, :sent_at]
      t.index [:status, :scheduled_at]
      t.index [:source_type, :source_id]
    end
  end
end
