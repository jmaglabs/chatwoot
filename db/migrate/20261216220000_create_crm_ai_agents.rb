class CreateCrmAiAgents < ActiveRecord::Migration[8.0]
  def change
    create_agents
    create_agent_inboxes
    create_handoffs
  end

  private

  def create_agents
    create_table :crm_ai_agents do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }
      t.string :name, limit: 80, null: false
      t.boolean :enabled, null: false, default: false
      t.text :instructions
      t.text :knowledge
      t.jsonb :capabilities, null: false, default: ['handoff']
      t.bigint :handoff_team_id
      t.bigint :handoff_assignee_id
      t.text :handoff_message
      t.integer :max_replies_per_conversation, null: false, default: 20
      t.bigint :agent_bot_id
      t.timestamps
    end
  end

  def create_agent_inboxes
    create_table :crm_ai_agent_inboxes do |t|
      t.references :crm_ai_agent, null: false, foreign_key: { on_delete: :cascade }
      t.references :inbox, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.timestamps
    end
  end

  def create_handoffs
    create_table :crm_ai_handoffs do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :conversation, null: false, foreign_key: { on_delete: :cascade }
      # No foreign key: the history stays if the agent is deleted.
      t.bigint :crm_ai_agent_id
      t.string :reason, limit: 30, null: false
      t.string :status, limit: 20, null: false, default: 'open'
      t.text :summary
      t.bigint :acknowledged_by_id
      t.datetime :acknowledged_at
      t.bigint :released_by_id
      t.datetime :released_at
      t.timestamps

      t.index [:account_id, :status, :created_at]
      t.index :crm_ai_agent_id
    end
  end
end
