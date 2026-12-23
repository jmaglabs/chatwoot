# Imagens e vídeos of the AI agents (Crm::Ai::MediaCreation): each agent may
# create images, or images and videos, with the account's OpenRouter key, when
# the administrator turns it on. Off for every agent that exists.
class AddMediaCreationToCrmAiAgents < ActiveRecord::Migration[7.1]
  def change
    change_table :crm_ai_agents, bulk: true do |t|
      t.string :media_creation, limit: 20, default: 'off', null: false
      t.string :image_model, limit: 120
      t.string :video_model, limit: 120
    end
  end
end
