# Work the AI agents hand in ("Entregas") and the requests that repeat at set
# times ("Rotinas").
class CreateCrmAiDeliveriesAndRoutines < ActiveRecord::Migration[7.1]
  def change
    create_routines
    create_deliveries
  end

  private

  def create_routines
    create_table :crm_ai_routines do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }
      # Blank: the request goes to the general agent, which splits it.
      t.references :agent, foreign_key: { to_table: :crm_ai_agents, on_delete: :cascade }
      t.references :user, foreign_key: { on_delete: :nullify }, index: false
      t.bigint :thread_id
      t.string :title, limit: 120, null: false
      t.text :request, null: false
      t.string :frequency, limit: 10, null: false, default: 'weekly'
      t.integer :weekday, null: false, default: 1
      t.integer :month_day, null: false, default: 1
      t.integer :hour, null: false, default: 8
      t.boolean :enabled, null: false, default: false
      t.date :last_run_on
      t.string :last_error, limit: 60
      t.timestamps
    end
  end

  def create_deliveries
    create_table :crm_ai_deliveries do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :agent, foreign_key: { to_table: :crm_ai_agents, on_delete: :nullify }
      t.references :user, foreign_key: { on_delete: :nullify }, index: false
      t.references :routine, foreign_key: { to_table: :crm_ai_routines, on_delete: :nullify }
      t.string :agent_name, null: false, default: ''
      t.string :title, limit: 160, null: false
      t.text :request, null: false
      t.text :content, null: false, default: ''
      t.string :status, limit: 20, null: false, default: 'queued'
      t.string :error_code, limit: 60
      t.decimal :cost_cents, precision: 14, scale: 6, null: false, default: 0
      # Handed out without a person approving it: a routine or the general agent acting alone.
      t.boolean :automatic, null: false, default: false
      t.datetime :finished_at
      t.timestamps
    end
    add_index :crm_ai_deliveries, [:account_id, :created_at]
    add_index :crm_ai_deliveries, [:status, :updated_at]
  end
end
