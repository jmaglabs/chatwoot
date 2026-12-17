class AddApiKeyToCrmAiSettings < ActiveRecord::Migration[8.0]
  def change
    # Each account brings its own AI provider key (encrypted by Active Record
    # Encryption). Only the last characters (api_key_hint) are shown or audited.
    change_table :crm_ai_settings, bulk: true do |t|
      t.text :api_key
      t.string :api_key_hint, limit: 8
      t.datetime :api_key_updated_at
      t.string :api_base_url, limit: 2048
    end
  end
end
