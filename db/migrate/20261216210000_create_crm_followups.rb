class CreateCrmFollowups < ActiveRecord::Migration[8.0]
  def change
    create_flows
    create_runs
    create_run_events
  end

  private

  def create_flows
    create_table :crm_followup_flows do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :name, limit: 120, null: false
      t.text :description
      t.boolean :active, null: false, default: false
      # When the flow was last turned on: automatic triggers only enroll
      # conversations whose event happened after it.
      t.datetime :activated_at
      t.string :trigger_type, limit: 40, null: false
      t.jsonb :trigger_config, null: false, default: {}
      t.jsonb :steps, null: false, default: []
      t.boolean :stop_on_reply, null: false, default: true
      t.references :created_by, foreign_key: { to_table: :users, on_delete: :nullify }, index: false
      t.integer :runs_count, null: false, default: 0
      t.timestamps

      t.index 'account_id, lower(name)', unique: true, name: 'index_crm_followup_flows_on_account_and_lower_name'
      t.index [:account_id, :active, :trigger_type], name: 'index_crm_followup_flows_on_account_active_trigger'
    end
  end

  def create_runs
    create_table :crm_followup_runs do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :flow, null: false, foreign_key: { to_table: :crm_followup_flows, on_delete: :cascade }, index: false
      t.references :conversation, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :contact, foreign_key: { on_delete: :nullify }, index: false
      t.integer :status, null: false, default: 0
      t.jsonb :cursor, null: false, default: {}
      t.datetime :wake_at
      t.jsonb :repeat_counts, null: false, default: {}
      t.jsonb :state, null: false, default: {}
      t.references :started_by, foreign_key: { to_table: :users, on_delete: :nullify }, index: false
      t.string :start_reason, limit: 40
      t.string :end_reason, limit: 60
      t.datetime :ended_at
      t.timestamps
    end
    add_run_indexes
  end

  def add_run_indexes
    add_index :crm_followup_runs, [:flow_id, :conversation_id], unique: true, where: 'status IN (0, 1)',
                                                                name: 'index_crm_followup_runs_one_active_per_flow_and_conversation'
    add_index :crm_followup_runs, [:status, :wake_at]
    add_index :crm_followup_runs, [:conversation_id, :status]
    add_index :crm_followup_runs, [:flow_id, :created_at]
    add_index :crm_followup_runs, [:account_id, :status]
  end

  def create_run_events
    create_table :crm_followup_run_events do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :run, null: false, foreign_key: { to_table: :crm_followup_runs, on_delete: :cascade }, index: false
      t.string :step_id, limit: 40
      t.string :kind, limit: 40, null: false
      t.jsonb :detail, null: false, default: {}
      t.datetime :created_at, null: false

      t.index [:run_id, :created_at]
    end
  end
end
