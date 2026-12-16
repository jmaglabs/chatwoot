class CreateConversationReminders < ActiveRecord::Migration[8.0]
  def change
    create_table :conversation_reminders do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :conversation, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :user, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :created_by, foreign_key: { to_table: :users, on_delete: :nullify }, index: false
      t.datetime :remind_at, null: false
      t.text :note
      t.integer :status, null: false, default: 0
      t.boolean :cancel_on_reply, null: false, default: false
      t.datetime :armed_at, null: false
      t.datetime :notified_at
      t.datetime :completed_at
      t.string :cancelled_reason, limit: 40
      t.timestamps

      t.index [:status, :remind_at]
      t.index [:account_id, :user_id, :status, :remind_at]
      t.index [:account_id, :created_by_id, :status]
      t.index [:conversation_id, :status]
    end
  end
end
