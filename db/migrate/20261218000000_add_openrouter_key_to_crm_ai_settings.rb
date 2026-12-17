class AddOpenrouterKeyToCrmAiSettings < ActiveRecord::Migration[8.0]
  def change
    # OpenRouter key of the account, used by conversation classification and
    # Captain automation conditions. Encrypted like api_key; only the last
    # characters (openrouter_api_key_hint) are shown or audited.
    change_table :crm_ai_settings, bulk: true do |t|
      t.text :openrouter_api_key
      t.string :openrouter_api_key_hint, limit: 8
      t.datetime :openrouter_api_key_updated_at
    end
  end
end
