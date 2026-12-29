# Atendimento > Pendências: a reading that no longer counts, because a person marked it
# as done (settled_by_id) or because the conversation was resolved after it.
class AddSettledToCrmAiConversationAnalyses < ActiveRecord::Migration[7.1]
  def up
    change_table :crm_ai_conversation_analyses, bulk: true do |t|
      t.datetime :settled_at
      t.bigint :settled_by_id
    end
    settle_resolved
  end

  def down
    change_table :crm_ai_conversation_analyses, bulk: true do |t|
      t.remove :settled_at, :settled_by_id
    end
  end

  # Read while people were still answering, and resolved since (status 1): the list must not
  # show them again. "Analisar período" finds them, for whoever wants a new reading.
  def settle_resolved
    execute(<<~SQL.squish)
      UPDATE crm_ai_conversation_analyses SET settled_at = NOW() FROM conversations
      WHERE conversations.id = crm_ai_conversation_analyses.conversation_id AND conversations.status = 1
        AND crm_ai_conversation_analyses.situation IS NOT NULL AND crm_ai_conversation_analyses.settled_at IS NULL
    SQL
  end
end
