# Accesses an administrator gives to an external AI (Claude Code, Codex...) to configure the AI
# agents through the MCP server, and who wrote each draft, version and article: that access.
# replaces_id: the article an external AI wants to change; the new text waits turned off.
class CreateCrmAiMcpAccesses < ActiveRecord::Migration[8.0]
  def change
    create_table :crm_ai_mcp_accesses do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }
      t.references :created_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.string :name, null: false, limit: 60
      t.string :token_digest, null: false, limit: 64, index: { unique: true }
      t.string :token_hint, null: false, limit: 4
      t.boolean :can_save_drafts, null: false, default: true
      t.boolean :can_write_articles, null: false, default: true
      t.boolean :can_test, null: false, default: false
      t.boolean :can_publish, null: false, default: false
      t.datetime :last_used_at
      t.datetime :revoked_at
      t.timestamps
    end

    add_author :crm_ai_agents, :draft_mcp_access
    add_author :crm_ai_agent_versions, :mcp_access
    add_author :crm_knowledge_items, :mcp_access
    add_reference :crm_knowledge_items, :replaces, index: true,
                                                   foreign_key: { to_table: :crm_knowledge_items, on_delete: :nullify }
  end

  private

  def add_author(table, name)
    add_reference table, name, index: false, foreign_key: { to_table: :crm_ai_mcp_accesses, on_delete: :nullify }
  end
end
