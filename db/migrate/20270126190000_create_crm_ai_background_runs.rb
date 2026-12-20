# AI work that does not answer a customer (the daily reading of conversations
# for learnings, the review of what the AI could not solve, later the daily
# audit and the web searches): one row per run, shown in Uso da IA >
# Em segundo plano. Only counts and codes are saved, never customer text.
# Each AI call made during a run points to it (crm_ai_usages.background_run_id),
# so the run's tokens and cost are exact.
class CreateCrmAiBackgroundRuns < ActiveRecord::Migration[7.1]
  def change
    create_table :crm_ai_background_runs do |t|
      t.references :account, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.string :kind, limit: 40, null: false
      t.string :status, limit: 20, null: false, default: 'running'
      t.datetime :started_at, null: false
      t.datetime :finished_at
      t.integer :items_processed, null: false, default: 0
      t.integer :items_created, null: false, default: 0
      t.integer :calls, null: false, default: 0
      t.integer :failed_calls, null: false, default: 0
      t.integer :input_tokens, null: false, default: 0
      t.integer :output_tokens, null: false, default: 0
      t.decimal :cost_cents, precision: 14, scale: 6, null: false, default: 0
      t.string :error_code, limit: 60
      t.string :skip_reason, limit: 60
      t.jsonb :details, null: false, default: {}
      t.timestamps
    end
    add_indexes
  end

  private

  def add_indexes
    add_index :crm_ai_background_runs, [:account_id, :started_at], name: 'index_crm_ai_background_runs_on_account_started'
    add_index :crm_ai_background_runs, [:account_id, :kind, :started_at], name: 'index_crm_ai_background_runs_on_account_kind_started'

    add_column :crm_ai_usages, :background_run_id, :bigint
    add_index :crm_ai_usages, :background_run_id, where: 'background_run_id IS NOT NULL', name: 'index_crm_ai_usages_on_background_run_id'
  end
end
