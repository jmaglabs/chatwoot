# Curador, Auditor e Treinador: a reading may also suggest a resposta rápida
# (kind 'canned_response'); approving it creates the canned response, linked
# here. Only a new column: rolling back drops it and the rest stays.
class AddCannedResponseToCrmKnowledgeSuggestions < ActiveRecord::Migration[7.1]
  def change
    add_reference :crm_knowledge_suggestions, :canned_response, type: :integer, index: false,
                                                                foreign_key: { on_delete: :nullify }
  end
end
