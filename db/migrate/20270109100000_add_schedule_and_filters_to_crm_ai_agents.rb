# When an AI agent answers (its hours, national holidays, the notice outside
# them) and which new conversations it takes (filters). Empty: always, every one.
class AddScheduleAndFiltersToCrmAiAgents < ActiveRecord::Migration[7.1]
  def change
    change_table :crm_ai_agents, bulk: true do |t|
      t.jsonb :schedule
      t.boolean :closed_on_holidays, null: false, default: false
      t.text :out_of_hours_message
      t.jsonb :filters, null: false, default: {}
    end
  end
end
