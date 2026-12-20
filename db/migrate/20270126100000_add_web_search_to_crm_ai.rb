# Configurações da IA: what every AI agent of the account starts with (provider,
# model, language and tone), the web search of the account (switch, default,
# limit, main and reserve provider) and the keys of the web search services, one
# row per provider, encrypted like the AI keys. Each agent may follow the account
# (web_search 'account') or say yes or no itself.
class AddWebSearchToCrmAi < ActiveRecord::Migration[7.1]
  def change
    add_setting_columns
    add_agent_columns
    create_keys_table
  end

  private

  def add_setting_columns
    change_table :crm_ai_settings, bulk: true do |t|
      t.string :default_agent_provider, limit: 20
      t.string :default_agent_model, limit: 120
      t.string :agent_language, limit: 10
      t.string :agent_tone, limit: 20
      t.boolean :web_search_allowed, default: true, null: false
      t.boolean :web_search_default, default: false, null: false
      t.integer :web_search_max_per_conversation, default: 5, null: false
      t.string :web_search_provider, limit: 20
      t.string :web_search_fallback_provider, limit: 20
    end
  end

  def add_agent_columns
    change_table :crm_ai_agents, bulk: true do |t|
      t.string :web_search, limit: 10, default: 'account', null: false
      t.string :web_search_provider, limit: 20
    end
  end

  def create_keys_table
    create_table :crm_ai_web_search_keys do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :provider, limit: 20, null: false
      t.text :api_key, null: false
      t.string :api_key_hint, limit: 8
      t.datetime :api_key_updated_at
      t.boolean :enabled, default: true, null: false
      t.timestamps
    end
    add_index :crm_ai_web_search_keys, %i[account_id provider], unique: true
  end
end
