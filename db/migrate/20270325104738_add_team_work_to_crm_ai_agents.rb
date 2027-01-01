# AI agents working as a team: whom an agent may consult while it answers, and whether
# it asks a person before it changes something in another system.
class AddTeamWorkToCrmAiAgents < ActiveRecord::Migration[7.1]
  def change
    add_column :crm_ai_agents, :consult_agent_ids, :jsonb, null: false, default: []
    add_column :crm_ai_agents, :action_autonomy, :string, limit: 10, null: false, default: 'ask'
    # Agents that can already change something in another system keep doing it by
    # themselves: an action tool, or a server MCP (its tools not marked read only are actions).
    reversible { |direction| direction.up { execute(keep_current_behaviour) } }
    create_action_approvals
  end

  private

  def keep_current_behaviour
    <<~SQL.squish
      UPDATE crm_ai_agents SET action_autonomy = 'auto' WHERE EXISTS (
        SELECT 1 FROM jsonb_array_elements(crm_ai_agents.tool_choices) AS choice
        LEFT JOIN crm_ai_tools ON crm_ai_tools.id = (choice->>'tool_id')::bigint
        WHERE choice->>'mode' = 'action' OR crm_ai_tools.kind = 'mcp'
      )
    SQL
  end

  def create_action_approvals
    create_table :crm_ai_action_approvals do |t|
      t.references :account, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.references :crm_ai_agent, foreign_key: { on_delete: :nullify }
      t.references :conversation, null: false, foreign_key: { on_delete: :cascade }
      t.references :crm_ai_tool, null: false, foreign_key: { on_delete: :cascade }
      # As long as a tool of a server MCP may be named (CrmAiToolMcp::MCP_TOOL_NAME).
      t.string :mcp_tool_name, limit: 128
      t.string :label, limit: 200, null: false
      t.jsonb :arguments, null: false, default: {}
      t.string :status, limit: 10, null: false, default: 'pending'
      t.references :decided_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.datetime :decided_at
      t.integer :http_status
      t.timestamps
      t.index [:account_id, :status, :created_at]
    end
  end
end
