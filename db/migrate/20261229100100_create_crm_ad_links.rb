# Tracked links of the Google ads (CRM > Anúncios). WhatsApp does not say which
# Google ad a person came from, so the ad opens a page of ours (/l/:slug) and
# its button opens WhatsApp with a short code in the text.
#
# crm_ad_links: the page of each link, kept by the administrators.
# crm_ad_link_clicks: one row per button press, waiting for the message with its
# code. It is deleted when the message arrives (the data goes to the message)
# or after 30 days. No IP address and no contact.
# crm_ads.external_campaign_id: campaign of the ad, when the link brought it.
# Only adds: no row that exists today changes.
class CreateCrmAdLinks < ActiveRecord::Migration[8.0]
  def change
    create_links
    create_clicks
    add_column :crm_ads, :external_campaign_id, :string, limit: 64
  end

  private

  def create_links
    create_table :crm_ad_links do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }
      t.references :inbox, null: false, foreign_key: { on_delete: :cascade }
      t.string :slug, limit: 16, null: false, index: { unique: true }
      t.string :name, limit: 100, null: false
      t.string :title, limit: 100, null: false
      t.text :description
      t.text :message, null: false
      t.integer :clicks_count, null: false, default: 0
      t.integer :conversations_count, null: false, default: 0
      t.timestamps
    end
  end

  def create_clicks
    create_table :crm_ad_link_clicks do |t|
      t.references :ad_link, null: false, foreign_key: { to_table: :crm_ad_links, on_delete: :cascade }
      t.string :code, limit: 8, null: false, index: { unique: true }
      t.string :campaign_id, limit: 20
      t.string :ad_group_id, limit: 20
      t.string :creative_id, limit: 20
      t.string :gclid, limit: 255
      t.string :gbraid, limit: 255
      t.string :wbraid, limit: 255
      t.datetime :created_at, null: false, index: true
    end
  end
end
