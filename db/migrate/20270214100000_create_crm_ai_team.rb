# Equipe de IA: the AI agents with a job for the team (Analista, Prospector...),
# the chat of each person with them (Central de IA), the daily reports they
# schedule and the log of everything each agent did or proposed.
class CreateCrmAiTeam < ActiveRecord::Migration[7.1]
  def change # rubocop:disable Metrics/MethodLength, Metrics/AbcSize
    create_table :crm_ai_team_agents do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :kind, limit: 20, null: false
      t.boolean :enabled, null: false, default: true
      t.string :autonomy, limit: 20, null: false, default: 'suggest'
      t.integer :daily_limit, null: false, default: 20
      t.integer :monthly_limit, null: false, default: 300
      t.boolean :business_hours_only, null: false, default: true
      t.timestamps
      t.index [:account_id, :kind], unique: true
    end

    create_table :crm_ai_team_threads do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :user, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :title, limit: 120
      t.datetime :last_message_at
      t.timestamps
      t.index [:account_id, :user_id, :last_message_at], name: 'index_crm_ai_team_threads_on_owner_and_last'
    end

    create_table :crm_ai_team_messages do |t|
      t.references :thread, null: false, foreign_key: { to_table: :crm_ai_team_threads, on_delete: :cascade }, index: false
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :role, limit: 12, null: false
      t.string :agent_kind, limit: 20
      t.text :content, null: false, default: ''
      t.jsonb :actions, null: false, default: []
      t.string :status, limit: 20, null: false, default: 'ok'
      t.string :error_code, limit: 60
      t.bigint :conversation_id
      t.timestamps
      t.index [:thread_id, :id]
    end

    create_table :crm_ai_team_activities do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :agent_kind, limit: 20, null: false
      t.string :kind, limit: 20, null: false
      t.string :status, limit: 20, null: false
      t.string :action, limit: 40
      t.string :summary, limit: 500, null: false, default: ''
      t.jsonb :payload, null: false, default: {}
      t.jsonb :result, null: false, default: {}
      t.references :user, foreign_key: { on_delete: :nullify }, index: false
      t.references :decided_by, foreign_key: { to_table: :users, on_delete: :nullify }, index: false
      t.datetime :decided_at
      t.bigint :thread_id
      t.bigint :conversation_id
      t.timestamps
      t.index [:account_id, :created_at]
      t.index [:account_id, :status, :created_at]
      t.index [:account_id, :agent_kind, :created_at], name: 'index_crm_ai_team_activities_on_agent_and_date'
    end

    create_table :crm_ai_team_schedules do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :user, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :thread, foreign_key: { to_table: :crm_ai_team_threads, on_delete: :nullify }, index: false
      t.string :agent_kind, limit: 20, null: false
      t.string :prompt, limit: 500, null: false
      t.integer :hour, null: false, default: 8
      t.boolean :enabled, null: false, default: true
      t.date :last_run_on
      t.timestamps
      t.index [:account_id, :user_id]
      t.index [:enabled, :hour]
    end
  end
end
