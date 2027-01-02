# Short links (the Links system): an ending on the address that the installation gives to them
# (SHORT_LINKS_DOMAIN) opens a destination.
#
# short_links: the links of each account. The ending is one in the whole installation, because the
#   address is one for every account. A link can stop opening on a date (expires_at) or after a
#   number of clicks (max_clicks); without them it has no end.
# short_link_clicks: one row per opening, for the report. It says nothing about who opened: no IP
#   address, no browser name, no contact. Only the site it came from and the kind of device.
#   No foreign key to the links: a link can have millions of openings, so it is deleted at once and
#   they leave after it, in parts (ShortLinkClick.forget).
# short_link_retired_slugs: the endings of deleted links. They stay taken, so that what was printed
#   or sent never opens the page of another account.
#
# The three tables are new and no row of another table changes: nobody gets the new system here.
# Administrators open it where the installation has the address, and give it to who they choose.
class CreateShortLinks < ActiveRecord::Migration[8.0]
  def change
    create_links
    create_clicks
    create_table :short_link_retired_slugs do |t|
      t.string :slug, limit: 64, null: false, index: { unique: true }
      t.bigint :account_id, null: false
      t.datetime :created_at, null: false
    end
  end

  private

  def create_links
    create_table :short_links do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :created_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.string :slug, limit: 64, null: false, index: { unique: true }
      t.text :destination_url, null: false
      t.string :title, limit: 120
      t.boolean :active, null: false, default: true
      t.datetime :expires_at
      t.bigint :max_clicks
      %i[utm_source utm_medium utm_campaign utm_term utm_content].each { |tag| t.string tag, limit: 100 }
      t.bigint :clicks_count, null: false, default: 0
      t.datetime :last_clicked_at
      t.timestamps
      t.index [:account_id, :created_at]
    end
  end

  def create_clicks
    create_table :short_link_clicks do |t|
      t.bigint :short_link_id, null: false
      t.bigint :account_id, null: false
      t.string :referrer_host, limit: 100
      t.string :device, limit: 10, null: false
      t.datetime :created_at, null: false, index: true
      t.index [:short_link_id, :created_at]
      t.index [:account_id, :created_at]
    end
  end
end
