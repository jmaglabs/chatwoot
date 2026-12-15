class CreateMailboxTables < ActiveRecord::Migration[8.0]
  def change
    create_mailbox_stars
    create_mailbox_thread_states
    create_mailbox_drafts
  end

  private

  def create_mailbox_stars
    create_table :mailbox_stars do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :user, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :conversation, null: false, foreign_key: { on_delete: :cascade }
      t.timestamps

      t.index [:user_id, :conversation_id], unique: true
      t.index [:account_id, :user_id]
    end
  end

  def create_mailbox_thread_states
    create_table :mailbox_thread_states do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :conversation, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.references :moved_by, foreign_key: { to_table: :users, on_delete: :nullify }, index: false
      t.string :folder, null: false
      t.datetime :moved_at, null: false
      t.timestamps

      t.index [:account_id, :folder]
    end
  end

  def create_mailbox_drafts
    create_table :mailbox_drafts do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :user, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :inbox, foreign_key: { on_delete: :cascade }
      t.references :conversation, foreign_key: { on_delete: :cascade }
      t.references :forwarded_message, type: :integer, foreign_key: { to_table: :messages, on_delete: :nullify }, index: false
      t.string :mode, null: false, default: 'new'
      t.text :to_emails, array: true, null: false, default: []
      t.text :cc_emails, array: true, null: false, default: []
      t.text :bcc_emails, array: true, null: false, default: []
      t.string :subject, limit: 998
      t.text :content
      t.timestamps

      t.index [:account_id, :user_id, :updated_at]
    end
  end
end
