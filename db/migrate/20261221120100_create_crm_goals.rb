# CRM goals (Metas): a monthly target per seller (user_id) or for the whole
# team (user_id null), per funnel or for every funnel (funnel_id null). The
# target is a count of won cards or a won value in cents. Only adds a table.
class CreateCrmGoals < ActiveRecord::Migration[7.1]
  def change
    create_table :crm_goals do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :funnel, foreign_key: { to_table: :crm_funnels, on_delete: :cascade }
      t.references :user, foreign_key: { on_delete: :cascade }
      t.references :created_by, foreign_key: { to_table: :users, on_delete: :nullify }, index: false
      t.string :metric, limit: 20, null: false
      t.date :period_start, null: false
      t.bigint :target, null: false
      t.timestamps
    end

    # One goal per account, funnel (or all), seller (or team), metric and month.
    add_index :crm_goals, 'account_id, period_start, metric, COALESCE(funnel_id, 0), COALESCE(user_id, 0)',
              unique: true, name: 'index_crm_goals_uniqueness'
  end
end
