# Atendimento > Pendências: a reading that no longer counts, because a person marked it
# as done (settled_by_id) or because the conversation was resolved after it.
class AddSettledToCrmAiConversationAnalyses < ActiveRecord::Migration[7.1]
  def change
    change_table :crm_ai_conversation_analyses, bulk: true do |t|
      t.datetime :settled_at
      t.bigint :settled_by_id
    end
  end
end
