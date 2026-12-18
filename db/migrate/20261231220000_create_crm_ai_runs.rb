# What the AI agents did with each customer message, for the runs screen.
# New table only: nothing that exists changes, and runs exist from now on.
class CreateCrmAiRuns < ActiveRecord::Migration[7.1]
  def change
    create_table :crm_ai_runs do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :conversation, null: false, foreign_key: { on_delete: :cascade }
      t.references :crm_ai_agent, foreign_key: { on_delete: :nullify }
      t.string :kind, null: false, limit: 20
      t.bigint :source_id, null: false
      t.string :outcome, null: false, limit: 20, default: 'running'
      t.string :problem, limit: 60
      t.jsonb :steps, null: false, default: []
      t.integer :input_tokens, null: false, default: 0
      t.integer :output_tokens, null: false, default: 0
      t.decimal :cost_cents, null: false, default: 0, precision: 14, scale: 6
      t.datetime :finished_at
      t.timestamps
      t.index [:account_id, :created_at]
    end
  end
end
