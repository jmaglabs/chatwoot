class CreateCrmAiSettingsAndUsages < ActiveRecord::Migration[8.0]
  def change
    create_settings
    create_usages
  end

  private

  def create_settings
    create_table :crm_ai_settings do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.boolean :enabled, null: false, default: false
      t.integer :monthly_budget_cents
      t.string :provider, limit: 20
      t.string :model, limit: 120
      t.integer :alert_threshold_percent, null: false, default: 80
      t.datetime :threshold_alerted_at
      t.timestamps
    end
  end

  def create_usages
    create_table :crm_ai_usages do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :feature, limit: 40, null: false
      t.string :source_type, limit: 60
      t.bigint :source_id
      t.bigint :conversation_id
      t.string :provider, limit: 20
      t.string :model, limit: 120
      t.integer :input_tokens, null: false, default: 0
      t.integer :output_tokens, null: false, default: 0
      t.decimal :cost_cents, precision: 14, scale: 6, null: false, default: 0
      t.string :status, limit: 20, null: false
      t.string :error_code, limit: 60
      t.integer :latency_ms
      t.datetime :created_at, null: false

      t.index [:account_id, :created_at]
      t.index [:account_id, :feature, :created_at]
      t.index [:source_type, :source_id]
    end
  end
end
