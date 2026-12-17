class CreateCrmAds < ActiveRecord::Migration[8.0]
  def change
    create_ads
    create_ad_clicks
  end

  private

  # One row per ad (Click to WhatsApp, by the Meta ad id) that brought a
  # conversation to the account. Rows appear by themselves as ads arrive.
  def create_ads
    create_table :crm_ads do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :source_id, null: false, limit: 255
      t.string :source_type, limit: 20
      t.string :platform, limit: 20
      t.string :headline, limit: 255
      t.text :body
      t.text :source_url
      t.string :media_type, limit: 20
      t.text :image_url
      t.text :thumbnail_url
      t.integer :clicks_count, null: false, default: 0
      t.datetime :first_seen_at, null: false
      t.datetime :last_seen_at, null: false
      t.timestamps

      t.index [:account_id, :source_id], unique: true
      t.index [:account_id, :last_seen_at]
    end
  end

  # Each click on an ad: the message that came with it. Deleting the
  # conversation or the contact keeps the click for the totals.
  def create_ad_clicks
    create_table :crm_ad_clicks do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :ad, null: false, foreign_key: { to_table: :crm_ads, on_delete: :cascade }, index: false
      t.references :message, foreign_key: { on_delete: :nullify }, index: { unique: true }
      t.references :conversation, foreign_key: { on_delete: :nullify }
      t.references :contact, foreign_key: { on_delete: :nullify }
      t.references :inbox, foreign_key: { on_delete: :nullify }, index: false
      t.string :ctwa_clid, limit: 255
      t.datetime :clicked_at, null: false
      t.timestamps

      t.index [:ad_id, :clicked_at]
      t.index [:account_id, :clicked_at]
    end
  end
end
