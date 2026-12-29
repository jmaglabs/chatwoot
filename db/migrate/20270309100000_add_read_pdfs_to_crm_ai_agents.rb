# The AI agent reads the PDFs of the customer, next to audios and photos. Starts off.
class AddReadPdfsToCrmAiAgents < ActiveRecord::Migration[7.1]
  def change
    add_column :crm_ai_agents, :read_pdfs, :boolean, null: false, default: false
  end
end
