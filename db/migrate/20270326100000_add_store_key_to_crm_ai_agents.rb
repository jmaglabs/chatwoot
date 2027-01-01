# Which template of the agent store an agent was hired from (Crm::AiAgents::Store).
# One of each per account; deleting the agent frees it.
class AddStoreKeyToCrmAiAgents < ActiveRecord::Migration[7.1]
  def change
    add_column :crm_ai_agents, :store_key, :string, limit: 30
    add_index :crm_ai_agents, [:account_id, :store_key], unique: true, where: 'store_key IS NOT NULL',
                                                         name: 'index_crm_ai_agents_on_account_and_store_key'
  end
end
