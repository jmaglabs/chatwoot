# Instruções personalizadas of an agent of the Equipe de IA: what an
# administrator adds to the fixed rules of the agent. Empty: only the rules.
class AddCustomInstructionsToCrmAiTeamAgents < ActiveRecord::Migration[7.1]
  def change
    add_column :crm_ai_team_agents, :custom_instructions, :text, null: false, default: ''
  end
end
