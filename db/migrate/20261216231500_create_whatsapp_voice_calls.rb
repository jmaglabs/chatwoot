class CreateWhatsappVoiceCalls < ActiveRecord::Migration[7.1]
  def change
    create_table :whatsapp_voice_calls do |t|
      add_references(t)
      add_call_columns(t)
      t.timestamps
    end

    add_index :whatsapp_voice_calls, :provider_call_id, unique: true
    add_index :whatsapp_voice_calls, [:account_id, :created_at]
    add_index :whatsapp_voice_calls, [:inbox_id, :status]
  end

  private

  def add_references(table)
    table.references :account, null: false, foreign_key: { on_delete: :cascade }
    table.references :inbox, null: false, foreign_key: { on_delete: :cascade }
    table.references :contact, null: true, foreign_key: { on_delete: :nullify }
    table.references :conversation, null: true, foreign_key: { on_delete: :nullify }
    table.references :message, null: true, foreign_key: { on_delete: :nullify }
    table.references :agent, null: true, foreign_key: { to_table: :users, on_delete: :nullify }
  end

  def add_call_columns(table)
    table.string :provider_call_id, null: false
    table.string :direction, null: false, default: 'inbound'
    table.string :status, null: false, default: 'ringing'
    table.text :sdp_offer
    table.text :sdp_answer
    table.datetime :answered_at
    table.datetime :ended_at
    table.integer :duration_seconds
    table.string :meta_status
    table.integer :error_code
    table.string :error_message
    table.jsonb :details, null: false, default: {}
  end
end
