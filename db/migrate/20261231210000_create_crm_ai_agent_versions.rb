# Switch, draft and history of the AI agents. The `enabled` column existed but
# was ignored, so every agent starts on: nothing changes for the agents that
# already answer. The columns of crm_ai_agents stay the published
# configuration; the draft and the versions only add to it.
class CreateCrmAiAgentVersions < ActiveRecord::Migration[7.1]
  def up
    add_column :crm_ai_agents, :draft, :jsonb
    add_column :crm_ai_agents, :draft_saved_at, :datetime
    add_column :crm_ai_agents, :draft_base_version, :integer
    add_column :crm_ai_agents, :published_version, :integer
    add_reference :crm_ai_agents, :draft_saved_by, foreign_key: { to_table: :users, on_delete: :nullify }, index: false

    create_table :crm_ai_agent_versions do |t|
      t.references :crm_ai_agent, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :user, foreign_key: { on_delete: :nullify }
      t.integer :number, null: false
      t.string :source, null: false, limit: 20
      t.jsonb :config, null: false, default: {}
      t.datetime :created_at, null: false
      t.index [:crm_ai_agent_id, :number], unique: true
    end

    turn_every_agent_on
  end

  def down
    drop_table :crm_ai_agent_versions
    remove_reference :crm_ai_agents, :draft_saved_by, foreign_key: { to_table: :users }, index: false
    remove_columns :crm_ai_agents, :draft, :draft_saved_at, :draft_base_version, :published_version
  end

  def turn_every_agent_on
    CrmAiAgent.reset_column_information
    CrmAiAgent.where(enabled: false).update_all(enabled: true) # rubocop:disable Rails/SkipsModelValidations
  end
end
