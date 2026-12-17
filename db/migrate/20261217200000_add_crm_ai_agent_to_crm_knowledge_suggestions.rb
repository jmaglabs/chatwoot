class AddCrmAiAgentToCrmKnowledgeSuggestions < ActiveRecord::Migration[8.0]
  def change
    # Suggestions of kind 'instruction' (text to add to an AI agent's
    # instructions, approved by an administrator) point to the agent; they
    # go away with it.
    add_reference :crm_knowledge_suggestions, :crm_ai_agent, foreign_key: { on_delete: :cascade }
  end
end
