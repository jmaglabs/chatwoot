# Saved views of the leads page: a name and the filters (tab, origin and next
# step). A view is personal, or shared with the whole team of the account.
class CreateCrmLeadViews < ActiveRecord::Migration[7.1]
  def change
    create_table :crm_lead_views do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :user, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :name, null: false, limit: 60
      t.jsonb :filters, null: false, default: {}
      t.boolean :shared, null: false, default: false
      t.timestamps
    end
    add_index :crm_lead_views, [:account_id, :user_id]
    add_index :crm_lead_views, [:account_id, :shared]
  end
end
