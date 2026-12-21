# LGPD (Configurações > Privacidade (LGPD)): one row per anonymized contact.
# Keeps who, when, why and how many records changed, never the old personal
# data. The unique index stops a contact from being anonymized twice at once.
class CreateLgpdAnonymizations < ActiveRecord::Migration[7.1]
  def change
    create_table :lgpd_anonymizations do |t|
      t.references :account, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.bigint :contact_id, null: false
      t.references :requested_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.string :source, limit: 20, null: false, default: 'manual'
      t.string :status, limit: 20, null: false, default: 'pending'
      t.string :reason, limit: 500
      t.jsonb :counts, null: false, default: {}
      t.string :error_code, limit: 60
      t.datetime :started_at
      t.datetime :finished_at
      t.timestamps
    end
    add_index :lgpd_anonymizations, [:account_id, :contact_id], unique: true, name: 'index_lgpd_anonymizations_on_account_contact'
    add_index :lgpd_anonymizations, [:account_id, :created_at], name: 'index_lgpd_anonymizations_on_account_created'
  end
end
