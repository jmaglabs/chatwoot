# An account can save several keys of the same AI provider, each with a name, and put them in one
# list: the main AI and its reserves (crm_ai_settings.ai_chain, see Crm::Ai::AccountChain).
#
# Voice services keep one key each; only OpenRouter, which is an AI provider too, takes several.
# last_error_*: the provider refused the key (wrong key or no credit), so the calls go to a reserve.
#
# Down keeps the oldest key of each provider, the one in use when there is no list.
class AllowSeveralAiKeysPerProvider < ActiveRecord::Migration[7.1]
  TABLES = %i[crm_ai_provider_keys crm_ai_voice_keys].freeze
  ONE_KEY_INDEX = 'index_crm_ai_voice_keys_one_per_voice_service'.freeze

  def up
    TABLES.each do |table|
      add_column table, :name, :string, limit: 60
      add_column table, :last_error_code, :string, limit: 30
      add_column table, :last_error_at, :datetime
      remove_index table, column: %i[account_id provider]
      add_index table, %i[account_id provider]
    end
    add_index :crm_ai_voice_keys, %i[account_id provider], unique: true, where: "provider <> 'openrouter'", name: ONE_KEY_INDEX
    add_column :crm_ai_settings, :ai_chain, :jsonb, null: false, default: []
  end

  def down
    remove_column :crm_ai_settings, :ai_chain
    remove_index :crm_ai_voice_keys, name: ONE_KEY_INDEX
    TABLES.each do |table|
      execute("DELETE FROM #{table} newer USING #{table} older " \
              'WHERE older.account_id = newer.account_id AND older.provider = newer.provider AND older.id < newer.id')
      remove_index table, column: %i[account_id provider]
      add_index table, %i[account_id provider], unique: true
      remove_columns table, :name, :last_error_code, :last_error_at
    end
  end
end
