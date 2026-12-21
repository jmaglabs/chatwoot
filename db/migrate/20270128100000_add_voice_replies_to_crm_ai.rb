# Respostas em áudio of the AI agents: each agent may answer with a voice
# message when the customer sent an audio (when_audio) or always, with a voice
# of a provider the account has a key of. OpenAI uses the key of Provedores;
# the other voice services keep their key here, one row per provider,
# encrypted like the AI keys.
class AddVoiceRepliesToCrmAi < ActiveRecord::Migration[7.1]
  def change
    change_table :crm_ai_agents, bulk: true do |t|
      t.string :voice_reply, limit: 20, default: 'off', null: false
      t.string :voice_provider, limit: 20
      t.string :voice_id, limit: 120
      t.decimal :voice_speed, precision: 3, scale: 2
    end

    create_table :crm_ai_voice_keys do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :provider, limit: 20, null: false
      t.text :api_key, null: false
      t.string :api_key_hint, limit: 8
      t.datetime :api_key_updated_at
      t.boolean :enabled, default: true, null: false
      t.timestamps
    end
    add_index :crm_ai_voice_keys, %i[account_id provider], unique: true
  end
end
