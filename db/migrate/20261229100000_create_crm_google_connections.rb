# Google Ads of an account, for the ads report (CRM > Anúncios).
#
# crm_google_connections: the Google login an administrator connected. Only the
# encrypted refresh token is kept; nothing is read until an ad account is chosen.
# crm_ad_accounts.login_external_id: the manager account (MCC) through which a
# Google ad account is read; empty when the login reaches it directly.
# Only adds: no row that exists today changes.
class CreateCrmGoogleConnections < ActiveRecord::Migration[8.0]
  def change
    create_table :crm_google_connections do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.references :connected_by, foreign_key: { to_table: :users, on_delete: :nullify }, index: false
      t.text :refresh_token
      t.string :token_status, limit: 30, null: false, default: 'missing'
      t.string :token_error, limit: 255
      t.datetime :token_checked_at
      t.datetime :connected_at
      t.timestamps
    end
    add_column :crm_ad_accounts, :login_external_id, :string, limit: 64
  end
end
