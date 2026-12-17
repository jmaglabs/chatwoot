class CreateCrmKnowledgeSuggestions < ActiveRecord::Migration[8.0]
  def change
    # Self-learning stays off until an administrator turns it on; the cursor
    # keeps the daily run from reading the same conversations twice.
    change_table :crm_ai_settings, bulk: true do |t|
      t.boolean :self_learning_enabled, null: false, default: false
      t.datetime :self_learning_checked_until
    end

    # What the daily run found in conversations, waiting for an administrator:
    # approved ones become knowledge items (kind 'knowledge') or notes of the
    # contact (kind 'contact_memory'); nothing goes in alone. Contact
    # suggestions are deleted with the contact.
    create_table :crm_knowledge_suggestions do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :kind, null: false, default: 'knowledge', limit: 20
      t.string :title, limit: 150
      t.text :content, null: false
      t.string :status, null: false, default: 'pending', limit: 20
      t.references :contact, foreign_key: { on_delete: :cascade }
      t.references :source_conversation, foreign_key: { to_table: :conversations, on_delete: :nullify }, index: false
      t.references :knowledge_item, foreign_key: { to_table: :crm_knowledge_items, on_delete: :nullify }, index: false
      t.references :contact_memory, foreign_key: { to_table: :crm_contact_memories, on_delete: :nullify }, index: false
      t.references :reviewed_by, foreign_key: { to_table: :users, on_delete: :nullify }, index: false
      t.datetime :reviewed_at
      t.timestamps

      t.index [:account_id, :status, :created_at], name: 'index_crm_knowledge_suggestions_on_account_status_created'
    end
  end
end
