class CreateCrmSendStop < ActiveRecord::Migration[8.0]
  def change
    create_contact_opt_outs
    create_send_settings
  end

  private

  # Contacts that asked not to receive automated messages. The source message
  # and the user who marked it are kept for history only, so deleting them
  # must not drop the opt-out (nullify instead of cascade).
  def create_contact_opt_outs
    create_table :crm_contact_opt_outs do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :contact, null: false, foreign_key: { on_delete: :cascade }
      t.string :reason, limit: 20, null: false
      t.string :keyword, limit: 60
      t.references :source_message, foreign_key: { to_table: :messages, on_delete: :nullify }, index: false
      t.references :created_by, foreign_key: { to_table: :users, on_delete: :nullify }, index: false
      t.timestamps

      t.index [:account_id, :contact_id], unique: true
    end
  end

  def create_send_settings
    create_table :crm_send_settings do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.string :opt_out_keywords, array: true, null: false, default: %w[SAIR PARAR STOP CANCELAR]
      t.boolean :opt_out_enabled, null: false, default: true
      t.boolean :paused, null: false, default: false
      t.datetime :paused_at
      t.references :paused_by, foreign_key: { to_table: :users, on_delete: :nullify }, index: false
      t.string :pause_reason, limit: 255
      t.timestamps
    end
  end
end
