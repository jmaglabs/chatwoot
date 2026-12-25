# Atendimento > Pendências (Crm::Ai::PendingAnalysis): what the AI read in a
# conversation, when an administrator asked for it: the situation (needs a
# reply, waiting for the customer, a promise of the team still open, resolved,
# nothing to do), the reason in one line and the next step. One row per
# conversation; analysing again replaces it. Never sends anything to the
# customer nor changes the conversation.
class CreateCrmAiConversationAnalyses < ActiveRecord::Migration[7.1]
  def change
    create_table :crm_ai_conversation_analyses do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :conversation, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.string :situation, limit: 20
      t.string :reason, limit: 300
      t.string :next_step, limit: 400
      t.datetime :analyzed_at
      t.bigint :last_message_id
      t.string :model, limit: 120
      t.bigint :analyzed_by_id
      t.string :error_code, limit: 60
      # The run (CrmAiBackgroundRun) that still has to analyse it, or nil.
      t.bigint :queued_run_id
      t.timestamps
    end
    add_index :crm_ai_conversation_analyses, [:account_id, :situation], name: 'index_crm_ai_conversation_analyses_on_situation'
    add_index :crm_ai_conversation_analyses, :queued_run_id, where: 'queued_run_id IS NOT NULL',
                                                             name: 'index_crm_ai_conversation_analyses_on_queued_run'
  end
end
