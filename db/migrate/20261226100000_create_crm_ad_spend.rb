# Ad spend of the account (CRM > Anúncios), read from the ad platform.
#
# crm_ad_accounts: the ad accounts an administrator chose, and how far each one
# was read. Nothing is read until a row is enabled.
# crm_ad_spends: one row per ad per day with what it cost. Numbers only, no
# customer data.
# crm_meta_connections.ads_permission: whether the saved token can read ads
# (`ads_read`), apart from the Conversions API permissions (token_status).
# Only adds: no row that exists today changes.
class CreateCrmAdSpend < ActiveRecord::Migration[8.0]
  def change
    create_ad_accounts
    create_ad_spends
    add_column :crm_meta_connections, :ads_permission, :string, limit: 20, null: false, default: 'unchecked'
  end

  private

  def create_ad_accounts
    create_table :crm_ad_accounts do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :platform, limit: 20, null: false
      t.string :external_id, limit: 64, null: false
      t.string :name, limit: 255
      t.string :currency, limit: 3
      t.string :time_zone, limit: 64
      t.boolean :enabled, null: false, default: false
      t.string :sync_status, limit: 20, null: false, default: 'pending'
      t.string :sync_error, limit: 255
      t.datetime :access_alerted_at
      t.datetime :last_synced_at
      t.datetime :retry_at
      t.date :synced_through
      t.date :history_start
      t.date :history_loaded_from
      t.timestamps
      t.index [:account_id, :platform, :external_id], unique: true, name: 'index_crm_ad_accounts_on_account_platform_external'
    end
  end

  def create_ad_spends
    create_table :crm_ad_spends do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :ad_account, null: false, foreign_key: { to_table: :crm_ad_accounts, on_delete: :cascade }, index: false
      t.string :platform, limit: 20, null: false
      t.date :date, null: false
      add_ad_ids(t)
      t.decimal :spend, precision: 15, scale: 4, null: false, default: 0
      t.bigint :impressions, null: false, default: 0
      t.bigint :clicks, null: false, default: 0
      t.string :currency, limit: 3, null: false
      t.timestamps
      t.index [:ad_account_id, :external_ad_id, :date], unique: true, name: 'index_crm_ad_spends_on_ad_account_ad_and_date'
      t.index [:account_id, :date]
    end
  end

  def add_ad_ids(table)
    table.string :external_campaign_id, limit: 64
    table.string :campaign_name, limit: 255
    table.string :external_adset_id, limit: 64
    table.string :adset_name, limit: 255
    table.string :external_ad_id, limit: 64, null: false
    table.string :ad_name, limit: 255
  end
end
