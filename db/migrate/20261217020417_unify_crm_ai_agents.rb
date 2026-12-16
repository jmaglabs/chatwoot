# Agentes de IA unificados: several agents per inbox (one triage agent that
# routes to specialists), links agent -> agent, the agent currently handling
# each conversation, and no on/off switch (an agent acts where it is linked).
# Each inbox uses internal AI agents or an external bot, never both: inboxes
# that have an external bot today keep it and lose their internal agent links.
class UnifyCrmAiAgents < ActiveRecord::Migration[7.1]
  def up
    add_column :crm_ai_agents, :role, :string, limit: 20, null: false, default: 'specialist'
    add_column :crm_ai_agents, :routing_description, :text
    change_column_default :crm_ai_agents, :enabled, from: false, to: true
    execute 'UPDATE crm_ai_agents SET enabled = TRUE'
    change_column_default :crm_ai_settings, :enabled, from: false, to: true
    execute 'UPDATE crm_ai_settings SET enabled = TRUE'

    remove_index :crm_ai_agent_inboxes, :inbox_id
    add_index :crm_ai_agent_inboxes, :inbox_id
    add_index :crm_ai_agent_inboxes, [:crm_ai_agent_id, :inbox_id], unique: true, name: 'index_crm_ai_agent_inboxes_on_agent_and_inbox'

    create_routes
    create_conversation_agents
    keep_external_bots
  end

  def down
    drop_table :crm_ai_conversation_agents
    drop_table :crm_ai_agent_routes
    remove_index :crm_ai_agent_inboxes, name: 'index_crm_ai_agent_inboxes_on_agent_and_inbox'
    remove_index :crm_ai_agent_inboxes, :inbox_id
    # Keeps the oldest link of each inbox so the old unique index fits again.
    execute <<~SQL.squish
      DELETE FROM crm_ai_agent_inboxes a USING crm_ai_agent_inboxes b
      WHERE a.inbox_id = b.inbox_id AND a.id > b.id
    SQL
    add_index :crm_ai_agent_inboxes, :inbox_id, unique: true
    change_column_default :crm_ai_settings, :enabled, from: true, to: false
    change_column_default :crm_ai_agents, :enabled, from: true, to: false
    remove_column :crm_ai_agents, :routing_description
    remove_column :crm_ai_agents, :role
  end

  private

  def keep_external_bots
    execute <<~SQL.squish
      DELETE FROM crm_ai_agent_inboxes WHERE inbox_id IN (
        SELECT abi.inbox_id FROM agent_bot_inboxes abi JOIN agent_bots ab ON ab.id = abi.agent_bot_id
        WHERE abi.status = 0 AND NOT (COALESCE(ab.bot_config, '{}'::jsonb) ? 'crm_ai_agent')
        UNION
        SELECT inbox_id FROM integrations_hooks WHERE app_id = 'dialogflow' AND status = 1 AND inbox_id IS NOT NULL
      )
    SQL
  end

  def create_routes
    create_table :crm_ai_agent_routes do |t|
      t.references :crm_ai_agent, null: false, foreign_key: { on_delete: :cascade }
      t.references :target_agent, null: false, foreign_key: { to_table: :crm_ai_agents, on_delete: :cascade }
      t.timestamps
      t.index [:crm_ai_agent_id, :target_agent_id], unique: true, name: 'index_crm_ai_agent_routes_on_agent_and_target'
    end
  end

  def create_conversation_agents
    create_table :crm_ai_conversation_agents do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :conversation, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.references :crm_ai_agent, null: false, foreign_key: { on_delete: :cascade }
      t.bigint :routed_from_agent_id
      t.timestamps
    end
  end
end
