class CreateCrmAiActionEvents < ActiveRecord::Migration[8.0]
  # One row per action an AI agent did in a conversation (card moved, case
  # opened, follow-up started or stopped), for the AI report. Only actions that
  # happened are recorded; refused calls stay only in the private note.
  # No foreign keys besides the account: the history outlives deleted
  # conversations and agents.
  def change
    create_table :crm_ai_action_events do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.bigint :conversation_id
      t.bigint :crm_ai_agent_id
      t.string :action, null: false, limit: 30
      t.datetime :created_at, null: false

      t.index [:account_id, :created_at]
    end
  end
end
