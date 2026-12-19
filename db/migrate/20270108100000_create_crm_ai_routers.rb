# The router takes the place of the triage role: it only sorts the messages of
# a customer by subject and never writes to them. Only adds: the role of the
# agents and their links stay in the database, the role without use.
#
# Each triage agent that could pass conversations becomes a router, on or off as
# the agent was, with itself as the fallback agent (who answers in doubt) and the
# agents it worked with as subjects. A router that is on takes over the inboxes
# of its triage agent.
class CreateCrmAiRouters < ActiveRecord::Migration[7.1]
  def up
    create_routers
    create_intents
    create_router_inboxes
    change_table :crm_ai_conversation_agents, bulk: true do |t|
      # An agent passed the conversation on purpose: the router leaves it there.
      t.boolean :passed_on_purpose, null: false, default: false
      t.references :crm_ai_router_intent, foreign_key: { on_delete: :nullify }
    end
    convert_triage_agents
  end

  def down
    change_table :crm_ai_conversation_agents, bulk: true do |t|
      t.remove_references :crm_ai_router_intent, foreign_key: true
      t.remove :passed_on_purpose
    end
    drop_table :crm_ai_router_inboxes
    drop_table :crm_ai_router_intents
    drop_table :crm_ai_routers
  end

  private

  def create_routers
    create_table :crm_ai_routers do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }
      t.string :name, limit: 80, null: false
      t.boolean :enabled, null: false, default: false
      t.string :provider, limit: 20
      t.string :model, limit: 120
      t.integer :min_confidence, null: false, default: 60
      t.integer :context_messages, null: false, default: 8
      t.references :fallback_agent, foreign_key: { to_table: :crm_ai_agents, on_delete: :nullify }
      t.text :switch_message
      t.timestamps
    end
  end

  def create_intents
    create_table :crm_ai_router_intents do |t|
      t.references :crm_ai_router, null: false, foreign_key: { on_delete: :cascade }
      t.references :crm_ai_agent, null: false, foreign_key: { on_delete: :cascade }
      t.string :name, limit: 80, null: false
      t.text :description, null: false
      t.jsonb :examples, null: false, default: []
      t.integer :position, null: false, default: 0
      t.timestamps
    end
  end

  def create_router_inboxes
    create_table :crm_ai_router_inboxes do |t|
      t.references :crm_ai_router, null: false, foreign_key: { on_delete: :cascade }
      t.references :inbox, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.timestamps
    end
  end

  # The agents a triage agent works with: the ones of its inboxes and the ones it may pass to.
  PARTNERS = <<~SQL.squish.freeze
    SELECT mine.crm_ai_agent_id AS triage_id, others.crm_ai_agent_id AS partner_id
    FROM crm_ai_agent_inboxes mine
    JOIN crm_ai_agent_inboxes others ON others.inbox_id = mine.inbox_id AND others.crm_ai_agent_id <> mine.crm_ai_agent_id
    UNION SELECT crm_ai_agent_id, target_agent_id FROM crm_ai_agent_routes
  SQL

  def convert_triage_agents
    select_rows(<<~SQL.squish).each { |id, enabled| convert_triage_agent(id, enabled) }
      SELECT agents.id, agents.enabled FROM crm_ai_agents agents
      WHERE agents.role = 'triage' AND agents.id IN (SELECT triage_id FROM (#{PARTNERS}) partners) ORDER BY agents.id
    SQL
  end

  def convert_triage_agent(id, enabled)
    router_id = select_value(<<~SQL.squish)
      INSERT INTO crm_ai_routers (account_id, name, enabled, provider, model, fallback_agent_id, created_at, updated_at)
      SELECT account_id, name, enabled, provider, model, id, NOW(), NOW() FROM crm_ai_agents WHERE id = #{id.to_i} RETURNING id
    SQL
    add_subjects(router_id.to_i, id.to_i)
    take_inboxes(router_id.to_i, id.to_i) if enabled
  end

  def add_subjects(router_id, triage_id)
    # The names of the subjects are unique in a router; the names of the agents may repeat.
    execute(<<~SQL.squish)
      INSERT INTO crm_ai_router_intents (crm_ai_router_id, crm_ai_agent_id, name, description, position, created_at, updated_at)
      SELECT #{router_id}, agents.id,
             CASE WHEN ROW_NUMBER() OVER (PARTITION BY LOWER(agents.name) ORDER BY agents.id) = 1 THEN agents.name
                  ELSE LEFT(agents.name, 60) || ' ' || agents.id END,
             COALESCE(NULLIF(agents.routing_description, ''), agents.name), ROW_NUMBER() OVER (ORDER BY agents.id) - 1, NOW(), NOW()
      FROM crm_ai_agents agents
      WHERE agents.id IN (SELECT partner_id FROM (#{PARTNERS}) partners WHERE triage_id = #{triage_id})
      ORDER BY agents.id LIMIT 20
    SQL
  end

  def take_inboxes(router_id, triage_id)
    # One triage agent per inbox was already the rule; ON CONFLICT is for data from before it.
    execute(<<~SQL.squish)
      INSERT INTO crm_ai_router_inboxes (crm_ai_router_id, inbox_id, created_at, updated_at)
      SELECT #{router_id}, inbox_id, NOW(), NOW() FROM crm_ai_agent_inboxes WHERE crm_ai_agent_id = #{triage_id}
      ON CONFLICT (inbox_id) DO NOTHING
    SQL
  end
end
