# Servers MCP of other systems as tools of the AI agents (CrmAiTool kind "mcp"):
# the tools of the server the administrator allowed, with what each one does and
# its parameters, as the server described them when they were chosen.
class AddMcpToolsToCrmAiTools < ActiveRecord::Migration[7.1]
  def change
    add_column :crm_ai_tools, :mcp_tools, :jsonb, null: false, default: []
  end
end
