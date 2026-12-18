# Last known state of what Meta warns about a WhatsApp account, a number or a template.
# One row per subject, so a webhook sent again never repeats the notice.
class CreateWhatsappAccountNotices < ActiveRecord::Migration[7.1]
  def change
    create_table :whatsapp_account_notices do |t|
      t.references :account, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.string :business_account_id, limit: 64, null: false
      t.string :phone_number_id, limit: 64, null: false, default: ''
      t.string :subject, limit: 120, null: false
      t.string :kind, limit: 60, null: false
      t.string :state, limit: 120, null: false
      t.jsonb :data, null: false, default: {}
      t.boolean :active, null: false, default: true
      t.datetime :occurred_at, null: false
      t.datetime :expires_at
      t.datetime :notified_at
      t.timestamps
    end
    add_index :whatsapp_account_notices, [:account_id, :business_account_id, :phone_number_id, :subject],
              unique: true, name: 'index_whatsapp_account_notices_uniqueness'
  end
end
