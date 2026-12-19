# What an AI agent reads besides text: the audios and the photos of the customer. Both start off.
class AddMediaToCrmAiAgents < ActiveRecord::Migration[7.1]
  def change
    change_table :crm_ai_agents, bulk: true do |t|
      t.boolean :hear_audio, null: false, default: false
      t.boolean :see_images, null: false, default: false
    end
  end
end
