class CreateConversationVideoCalls < ActiveRecord::Migration[8.0]
  def change
    create_table :conversation_video_calls do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :conversation, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :created_by, foreign_key: { to_table: :users, on_delete: :nullify }, index: false
      t.references :ended_by, foreign_key: { to_table: :users, on_delete: :nullify }, index: false
      t.string :token, null: false, limit: 64
      t.integer :status, null: false, default: 0
      t.datetime :expires_at, null: false
      t.datetime :guest_joined_at
      t.datetime :ended_at
      t.string :end_reason, limit: 20
      t.boolean :link_sent, null: false, default: false
      t.timestamps

      t.index :token, unique: true
      t.index [:conversation_id, :status]
      t.index [:account_id, :created_at]
    end
  end
end
