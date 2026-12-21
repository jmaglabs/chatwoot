# Contacts the AI must never answer, in any inbox (CrmContactAiBlock).
class CreateCrmContactAiBlocks < ActiveRecord::Migration[7.1]
  def change
    create_table :crm_contact_ai_blocks do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :contact, null: false, foreign_key: { on_delete: :cascade }
      t.references :created_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.timestamps
      t.index [:account_id, :contact_id], unique: true
    end
  end
end
