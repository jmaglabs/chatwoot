class CreateCrmKnowledgeAndContactMemories < ActiveRecord::Migration[8.0]
  def change
    create_knowledge_items
    create_contact_memories
  end

  private

  # Knowledge base of the account: short articles (prices, policies, how-tos)
  # the CRM AI reads when it answers or suggests a reply. Admins keep them.
  def create_knowledge_items
    create_table :crm_knowledge_items do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :title, null: false, limit: 150
      t.text :content, null: false
      t.boolean :active, null: false, default: true
      t.string :source, null: false, default: 'manual', limit: 20
      t.references :created_by, foreign_key: { to_table: :users, on_delete: :nullify }, index: false
      t.references :updated_by, foreign_key: { to_table: :users, on_delete: :nullify }, index: false
      t.timestamps

      t.index [:account_id, :active, :updated_at], name: 'index_crm_knowledge_items_on_account_active_updated'
    end
  end

  # What the team knows about a contact (preferences, context) that the AI
  # uses in that contact's conversations. Gone with the contact.
  def create_contact_memories
    create_table :crm_contact_memories do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :contact, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.text :content, null: false
      t.string :source, null: false, default: 'manual', limit: 20
      t.references :created_by, foreign_key: { to_table: :users, on_delete: :nullify }, index: false
      t.references :source_conversation, foreign_key: { to_table: :conversations, on_delete: :nullify }, index: false
      t.timestamps

      t.index [:account_id, :contact_id, :created_at], name: 'index_crm_contact_memories_on_account_contact_created'
    end
  end
end
