class CreateCrmLeadSources < ActiveRecord::Migration[8.0]
  def change
    create_lead_sources
    create_lead_source_events
  end

  private

  def create_lead_sources
    create_table :crm_lead_sources do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :name, null: false, limit: 120
      t.references :funnel, null: false, foreign_key: { to_table: :crm_funnels, on_delete: :cascade }
      # Nullified when the stage is deleted; the source then needs a new stage
      # (intake falls back to the first open stage of the funnel meanwhile).
      t.references :stage, foreign_key: { to_table: :crm_funnel_stages, on_delete: :nullify }
      t.references :inbox, foreign_key: { on_delete: :nullify }
      t.references :default_assignee, foreign_key: { to_table: :users, on_delete: :nullify }, index: false
      t.string :labels, array: true, null: false, default: []
      t.string :token, null: false
      t.boolean :active, null: false, default: false
      t.jsonb :field_mapping, null: false, default: {}
      t.integer :received_count, null: false, default: 0
      t.datetime :last_received_at
      t.timestamps

      t.index :token, unique: true
      t.index 'account_id, lower((name)::text)', unique: true, name: 'index_crm_lead_sources_on_account_id_and_lower_name'
    end
  end

  # Append-only log of what each source received: created_at is enough.
  def create_lead_source_events
    create_table :crm_lead_source_events do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }
      t.references :lead_source, null: false, foreign_key: { to_table: :crm_lead_sources, on_delete: :cascade }, index: false
      t.integer :status, null: false, default: 0
      t.jsonb :payload_excerpt, null: false, default: {}
      t.string :error_code, limit: 60
      t.references :contact, foreign_key: { on_delete: :nullify }, index: false
      t.references :task, foreign_key: { to_table: :crm_tasks, on_delete: :nullify }, index: false
      t.string :remote_ip_hash, limit: 64
      t.datetime :created_at, null: false

      t.index [:lead_source_id, :created_at]
      t.index :created_at
    end
  end
end
