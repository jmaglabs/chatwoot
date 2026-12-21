# LGPD (Configurações > Privacidade (LGPD)): the requests of the data subject
# (access, correction, anonymization, portability), with the 15-day deadline
# and the situation. No personal data besides the optional contact link.
class CreateLgpdRequests < ActiveRecord::Migration[7.1]
  def change
    create_table :lgpd_requests do |t|
      t.references :account, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.bigint :contact_id
      t.references :created_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.string :kind, limit: 20, null: false
      t.string :status, limit: 20, null: false, default: 'open'
      t.date :received_on, null: false
      t.date :due_on, null: false
      t.datetime :closed_at
      t.string :notes, limit: 1000
      t.timestamps
    end
    add_index :lgpd_requests, [:account_id, :status, :due_on], name: 'index_lgpd_requests_on_account_status_due'
    add_index :lgpd_requests, :contact_id, where: 'contact_id IS NOT NULL', name: 'index_lgpd_requests_on_contact_id'
  end
end
