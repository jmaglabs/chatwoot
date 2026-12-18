# An account can keep one key per AI provider now, and each AI agent has its own provider and
# model: there is no account-wide provider any more.
#
# - The key the account had becomes the key of its provider. The encrypted text is copied as it is
#   (never read nor printed), with its last characters, date and API address.
# - Agents of an account with a key get that provider and the model they already used.
# - AI without an agent (reply suggestions, classifiers...) starts with the same provider and model.
# - Accounts without a key get nothing: their administrators choose.
#
# No old column is removed, so the previous image keeps working after a rollback. A saved OpenRouter
# key stays where it is (encrypted and unused): OpenRouter is not a supported provider.
class CreateCrmAiProviderKeys < ActiveRecord::Migration[8.0]
  DEFAULT_PROVIDER = 'openai'.freeze
  # Defaults of each provider on the day of this migration, the model calls used when none was chosen.
  DEFAULT_MODELS = { 'openai' => 'gpt-6-luna', 'anthropic' => 'claude-haiku-4-5', 'gemini' => 'gemini-3.5-flash-lite' }.freeze

  def up
    create_table :crm_ai_provider_keys do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :provider, limit: 20, null: false
      t.text :api_key, null: false
      t.string :api_key_hint, limit: 8
      t.datetime :api_key_updated_at
      t.string :api_base_url, limit: 2048
      t.timestamps

      t.index [:account_id, :provider], unique: true
    end
    add_column :crm_ai_agents, :provider, :string, limit: 20
    add_column :crm_ai_settings, :agentless_provider, :string, limit: 20
    add_column :crm_ai_settings, :agentless_model, :string, limit: 120

    copy_account_choices
  end

  # The old format holds one key per account. Only an account whose old column is empty gets one back
  # (the provider of AI without an agent, else its first key); keys of other providers are lost.
  def down
    restore_account_keys
    clear_models_of_other_providers

    remove_column :crm_ai_settings, :agentless_model
    remove_column :crm_ai_settings, :agentless_provider
    remove_column :crm_ai_agents, :provider
    drop_table :crm_ai_provider_keys
  end

  def copy_account_choices
    copy_keys
    fill_agents
    fill_agentless
  end

  private

  def copy_keys
    execute <<~SQL.squish
      INSERT INTO crm_ai_provider_keys
                  (account_id, provider, api_key, api_key_hint, api_key_updated_at, api_base_url, created_at, updated_at)
      SELECT s.account_id, #{provider_of('s')}, s.api_key, s.api_key_hint, s.api_key_updated_at,
             NULLIF(s.api_base_url, ''), CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
      FROM crm_ai_settings s
      WHERE s.api_key IS NOT NULL AND s.api_key <> '' AND #{provider_of('s')} IN (#{DEFAULT_MODELS.keys.map { |slug| quote(slug) }.join(', ')})
      ON CONFLICT (account_id, provider) DO NOTHING
    SQL
  end

  def fill_agents
    execute <<~SQL.squish
      UPDATE crm_ai_agents a
      SET provider = k.provider, model = COALESCE(NULLIF(a.model, ''), #{model_in_use})
      FROM crm_ai_provider_keys k JOIN crm_ai_settings s ON s.account_id = k.account_id
      WHERE a.account_id = k.account_id AND a.provider IS NULL AND k.provider = #{provider_of('s')}
    SQL
  end

  def fill_agentless
    execute <<~SQL.squish
      UPDATE crm_ai_settings t
      SET agentless_provider = k.provider, agentless_model = #{model_in_use}
      FROM crm_ai_provider_keys k JOIN crm_ai_settings s ON s.account_id = k.account_id
      WHERE t.id = s.id AND t.agentless_provider IS NULL AND k.provider = #{provider_of('s')}
    SQL
  end

  # The model saved for the account only counted with its own API address.
  def model_in_use
    defaults = DEFAULT_MODELS.map { |slug, model| "WHEN #{quote(slug)} THEN #{quote(model)}" }.join(' ')
    "COALESCE(CASE WHEN k.api_base_url IS NOT NULL THEN NULLIF(s.model, '') END, CASE k.provider #{defaults} END)"
  end

  def provider_of(table)
    "COALESCE(NULLIF(#{table}.provider, ''), #{quote(DEFAULT_PROVIDER)})"
  end

  def restore_account_keys
    execute <<~SQL.squish
      INSERT INTO crm_ai_settings (account_id, created_at, updated_at)
      SELECT DISTINCT account_id, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP FROM crm_ai_provider_keys
      ON CONFLICT (account_id) DO NOTHING
    SQL
    execute <<~SQL.squish
      UPDATE crm_ai_settings t
      SET provider = k.provider, api_key = k.api_key, api_key_hint = k.api_key_hint, api_key_updated_at = k.api_key_updated_at,
          api_base_url = k.api_base_url, model = CASE WHEN k.provider = t.agentless_provider THEN t.agentless_model END
      FROM (SELECT DISTINCT ON (p.account_id) p.*
            FROM crm_ai_provider_keys p JOIN crm_ai_settings s ON s.account_id = p.account_id
            ORDER BY p.account_id, CASE WHEN p.provider = s.agentless_provider THEN 0 ELSE 1 END, p.id) k
      WHERE t.account_id = k.account_id AND (t.api_key IS NULL OR t.api_key = '')
    SQL
  end

  def clear_models_of_other_providers
    execute <<~SQL.squish
      UPDATE crm_ai_agents a SET model = NULL
      FROM crm_ai_settings s
      WHERE s.account_id = a.account_id AND a.provider IS NOT NULL AND a.provider <> #{provider_of('s')}
    SQL
  end
end
