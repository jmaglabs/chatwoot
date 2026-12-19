# Alerts of the Central de alertas about the monthly limit of AI spending: one per month, limit and
# level (the percentage the administrator chose, and 100 when the limit stopped the AI).
class CreateCrmAiBudgetAlerts < ActiveRecord::Migration[8.0]
  def change
    create_table :crm_ai_budget_alerts do |t|
      t.references :account, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.references :acknowledged_by, index: false, foreign_key: { to_table: :users, on_delete: :nullify }
      t.date :month, null: false
      t.integer :percent, null: false
      t.integer :budget_cents, null: false
      t.decimal :spent_cents, precision: 14, scale: 6, null: false
      t.datetime :acknowledged_at
      t.timestamps
    end

    add_index :crm_ai_budget_alerts, %i[account_id month budget_cents percent], unique: true, name: 'index_crm_ai_budget_alerts_once'
  end
end
