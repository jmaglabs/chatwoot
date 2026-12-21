# Menus by keys (URA) of the "Ligação (Twilio)" inboxes (JMAG Labs fork): the account keeps its menus,
# each inbox chooses which one answers (channel_twilio_voice.menu_settings, off by default).
class CreateTwilioVoiceMenus < ActiveRecord::Migration[7.1]
  def change
    create_table :twilio_voice_menus do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :name, limit: 60, null: false
      t.text :greeting, null: false, default: ''
      t.integer :timeout_seconds, null: false, default: 5
      t.integer :max_attempts, null: false, default: 3
      t.jsonb :options, null: false, default: []
      t.jsonb :fallback, null: false, default: {}
      t.timestamps
      t.index [:account_id, :name], unique: true
    end

    add_column :channel_twilio_voice, :menu_settings, :jsonb, null: false, default: {}
  end
end
