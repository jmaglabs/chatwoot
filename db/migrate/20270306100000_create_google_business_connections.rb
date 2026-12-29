# Google Business Profile (Google Meu Negócio) of an account.
#
# google_business_connections: the Google login an administrator connected. Only
# the encrypted refresh token is kept.
# google_business_profiles: the profiles of that login the account uses. The
# unique location_name is what keeps a profile in a single account.
# Only adds: no row that exists today changes.
class CreateGoogleBusinessConnections < ActiveRecord::Migration[8.0]
  def change
    create_connections
    create_profiles
  end

  private

  def create_connections
    create_table :google_business_connections do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.references :connected_by, foreign_key: { to_table: :users, on_delete: :nullify }, index: false
      t.text :refresh_token
      t.string :token_status, limit: 30, null: false, default: 'missing'
      t.string :token_error, limit: 255
      t.datetime :token_checked_at
      t.datetime :connected_at
      t.timestamps
    end
  end

  def create_profiles
    create_table :google_business_profiles do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }
      t.references :google_business_connection, null: false, foreign_key: { on_delete: :cascade },
                                                index: { name: 'index_google_business_profiles_on_connection_id' }
      t.string :google_account_name, null: false
      t.string :location_name, null: false, index: { unique: true }
      t.string :title, null: false
      t.string :address
      t.timestamps
    end
  end
end
