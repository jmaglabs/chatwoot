# A macro with a "wait for silence" step that is running or waiting in one
# conversation. See MacroRun.
class CreateMacroRuns < ActiveRecord::Migration[7.1]
  def change # rubocop:disable Metrics/MethodLength
    create_table :macro_runs do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }
      t.references :conversation, null: false, foreign_key: { on_delete: :cascade }
      t.references :macro, foreign_key: { on_delete: :nullify }
      t.references :user, foreign_key: { on_delete: :nullify }
      t.references :cancelled_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.string :macro_name, null: false
      # Copy of the macro steps at the start: editing or deleting the macro does not change a run.
      t.jsonb :actions, null: false, default: []
      t.integer :cursor, null: false, default: 0
      t.integer :status, null: false, default: 0
      t.datetime :waiting_since
      t.datetime :wake_at
      t.bigint :since_message_id
      t.boolean :resolved_before_wait, null: false, default: false
      t.string :end_reason, limit: 60
      t.datetime :ended_at
      t.timestamps
    end

    # Starting the same macro again while it runs or waits does nothing.
    add_index :macro_runs, [:conversation_id, :macro_id], unique: true, where: 'status IN (0, 1)', name: 'uniq_active_macro_run'
    add_index :macro_runs, [:status, :wake_at]
  end
end
