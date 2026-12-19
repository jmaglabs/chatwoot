# Company memory: short facts every AI agent of the account knows (opening
# hours, address, how the company speaks). `valid_until` is the last day a fact
# holds, in the time zone of the account; empty: it always holds.
class CreateCrmCompanyMemories < ActiveRecord::Migration[7.1]
  def change
    create_table :crm_company_memories do |t|
      t.references :account, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.text :content, null: false
      t.boolean :active, null: false, default: true
      t.date :valid_until
      t.string :source, limit: 20, null: false, default: 'manual'
      t.references :created_by, index: false, foreign_key: { to_table: :users, on_delete: :nullify }
      t.references :updated_by, index: false, foreign_key: { to_table: :users, on_delete: :nullify }
      t.timestamps
    end
    add_index :crm_company_memories, %i[account_id created_at], name: 'index_crm_company_memories_on_account_created'
    add_reference :crm_knowledge_suggestions, :company_memory, index: false,
                                                               foreign_key: { to_table: :crm_company_memories, on_delete: :nullify }
  end
end
