class CreateCrmLeads < ActiveRecord::Migration[8.0]
  def change
    create_lead_rules
    create_lead_marks
  end

  private

  # Rules that mark contacts as leads. The records a rule points to are
  # nullified when deleted: the rule then matches nothing until it is fixed.
  def create_lead_rules
    create_table :crm_lead_rules do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :name, null: false, limit: 120
      t.boolean :active, null: false, default: false
      t.string :condition_type, null: false, limit: 20
      t.references :inbox, foreign_key: { on_delete: :nullify }
      t.references :label, foreign_key: { on_delete: :nullify }
      t.references :lead_source, foreign_key: { to_table: :crm_lead_sources, on_delete: :nullify }
      t.string :keyword, limit: 255
      t.references :funnel, foreign_key: { to_table: :crm_funnels, on_delete: :nullify }
      t.references :stage, foreign_key: { to_table: :crm_funnel_stages, on_delete: :nullify }
      t.timestamps

      t.index 'account_id, lower((name)::text)', unique: true, name: 'index_crm_lead_rules_on_account_id_and_lower_name'
    end
  end

  # A lead is a contact with a mark: one row per contact. Inactive rows are
  # contacts unmarked by hand, which rules must not mark again.
  def create_lead_marks
    create_table :crm_lead_marks do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :contact, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.boolean :active, null: false, default: true
      t.string :origin, null: false, limit: 20
      t.string :origin_name, limit: 120
      t.references :rule, foreign_key: { to_table: :crm_lead_rules, on_delete: :nullify }
      t.references :lead_source, foreign_key: { to_table: :crm_lead_sources, on_delete: :nullify }
      t.references :marked_by, foreign_key: { to_table: :users, on_delete: :nullify }, index: false
      t.datetime :marked_at, null: false
      t.references :unmarked_by, foreign_key: { to_table: :users, on_delete: :nullify }, index: false
      t.datetime :unmarked_at
      t.timestamps

      t.index [:account_id, :active, :marked_at]
    end
  end
end
