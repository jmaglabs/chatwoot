# "Ligação (Twilio)" inboxes and their calls. Additive only: two new tables, nothing else changes.
class CreateTwilioVoiceChannelsAndCalls < ActiveRecord::Migration[8.0]
  def change
    create_channels
    create_calls
    add_call_indexes
    add_call_foreign_keys
  end

  private

  def create_channels
    create_table :channel_twilio_voice do |t|
      t.integer :account_id, null: false
      t.string :phone_number, null: false
      t.string :account_sid, null: false
      # Encrypted with Active Record encryption (see Channel::TwilioVoice); never stored in plain text.
      t.text :auth_token, null: false
      t.string :api_key_sid, null: false
      t.text :api_key_secret, null: false
      t.string :twiml_app_sid, null: false
      # Random part of the webhook URLs of this inbox.
      t.string :webhook_token, null: false
      t.boolean :recording_enabled, null: false, default: false
      t.integer :ring_seconds, null: false, default: 25
      t.timestamps
    end
    add_index :channel_twilio_voice, :account_id
    add_index :channel_twilio_voice, :phone_number, unique: true
    add_index :channel_twilio_voice, :webhook_token, unique: true
  end

  def create_calls
    create_table :twilio_voice_calls do |t|
      call_reference_columns(t)
      call_state_columns(t)
      t.jsonb :details, null: false, default: {}
      t.timestamps
    end
  end

  def call_reference_columns(table)
    table.bigint :account_id, null: false
    table.bigint :inbox_id, null: false
    table.bigint :contact_id
    table.bigint :conversation_id
    table.bigint :message_id
    table.bigint :agent_id
    # CallSid of the leg that started the call: the customer's call (inbound) or the agent's browser leg (outbound).
    table.string :provider_call_id, null: false
    # CallSid of the customer's leg, the one a transfer moves (inbound: same as provider_call_id).
    table.string :customer_call_sid
  end

  def call_state_columns(table)
    table.string :direction, null: false, default: 'inbound'
    table.string :status, null: false, default: 'ringing'
    table.string :from_number
    table.string :to_number
    table.string :conference_name
    table.datetime :answered_at
    table.datetime :ended_at
    table.integer :duration_seconds
    table.string :recording_sid
    table.integer :recording_duration
    table.string :twilio_status
    table.integer :error_code
    table.string :error_message
  end

  def add_call_indexes
    add_index :twilio_voice_calls, :provider_call_id, unique: true
    add_index :twilio_voice_calls, :customer_call_sid
    add_index :twilio_voice_calls, [:account_id, :created_at]
    add_index :twilio_voice_calls, [:inbox_id, :status]
    add_index :twilio_voice_calls, :contact_id
    add_index :twilio_voice_calls, :conversation_id
    add_index :twilio_voice_calls, :agent_id
  end

  def add_call_foreign_keys
    # Same rules as whatsapp_voice_calls: the call goes with its account/inbox, the log survives the rest.
    add_foreign_key :twilio_voice_calls, :accounts, on_delete: :cascade
    add_foreign_key :twilio_voice_calls, :inboxes, on_delete: :cascade
    add_foreign_key :twilio_voice_calls, :contacts, on_delete: :nullify
    add_foreign_key :twilio_voice_calls, :conversations, on_delete: :nullify
    add_foreign_key :twilio_voice_calls, :messages, on_delete: :nullify
    add_foreign_key :twilio_voice_calls, :users, column: :agent_id, on_delete: :nullify
  end
end
