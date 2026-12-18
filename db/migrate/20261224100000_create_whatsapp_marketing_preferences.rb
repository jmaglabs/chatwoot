# What a customer asked on WhatsApp about marketing messages (Meta's user_preferences webhook).
# Kept apart from crm_contact_opt_outs, which stops every automatic message and is marked by
# the team or by a keyword. Keyed by Meta's phone number id, so it outlives the inbox.
class CreateWhatsappMarketingPreferences < ActiveRecord::Migration[7.1]
  def change
    create_table :whatsapp_marketing_preferences do |t|
      t.references :account, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.references :contact, null: false, foreign_key: { on_delete: :cascade }
      t.string :phone_number_id, limit: 64, null: false
      t.boolean :opted_out, null: false, default: false
      t.datetime :changed_at, null: false
      t.timestamps
    end
    add_index :whatsapp_marketing_preferences, [:account_id, :contact_id, :phone_number_id],
              unique: true, name: 'index_whatsapp_marketing_preferences_uniqueness'
  end
end
