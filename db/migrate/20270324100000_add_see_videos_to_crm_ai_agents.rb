# The AI agent sees the videos of the customer, next to audios, photos and PDFs. Starts off.
class AddSeeVideosToCrmAiAgents < ActiveRecord::Migration[7.1]
  def change
    add_column :crm_ai_agents, :see_videos, :boolean, null: false, default: false
  end
end
