# Meta Conversions API (CAPI) per account, phase 1, sending part (PR B).
#
# crm_conversion_events: one row per conversion event of the account (lead,
# qualified lead, purchase...). The row is the outbox, the send history shown
# on the Meta page and, later, the source of the ads report. It never keeps a
# phone, an e-mail or a name: only ids, the Meta click id and the sale value.
# event_id is unique per account, so the same fact is never sent twice.
#
# crm_meta_connections gains the last alert sent to the account admins
# (token refused, events failing, sending silent), so each alert goes out at
# most once a day and the Meta page can show it.
class CreateCrmConversionEvents < ActiveRecord::Migration[8.0]
  def change
    create_events
    add_column :crm_meta_connections, :alert_kind, :string, limit: 30
    add_column :crm_meta_connections, :alert_message, :string, limit: 255
    add_column :crm_meta_connections, :alerted_at, :datetime
  end

  private

  def create_events
    create_table :crm_conversion_events do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      add_links(t)
      t.string :meta_event, limit: 40, null: false
      t.string :event_id, limit: 120, null: false
      t.datetime :event_time, null: false
      t.string :ctwa_clid, limit: 255
      t.decimal :value, precision: 12, scale: 2
      t.string :currency, limit: 3
      t.string :match_type, limit: 20, null: false, default: 'ctwa_clid'
      t.boolean :test, null: false, default: false
      add_delivery_fields(t)
      t.timestamps
      add_indexes(t)
    end
  end

  def add_links(table)
    table.references :inbox, foreign_key: { on_delete: :nullify }, index: false
    table.references :contact, foreign_key: { on_delete: :nullify }
    table.references :conversation, foreign_key: { on_delete: :nullify }, index: false
    table.references :task, foreign_key: { to_table: :crm_tasks, on_delete: :nullify }
    table.bigint :rule_id
    table.references :ad_click, foreign_key: { to_table: :crm_ad_clicks, on_delete: :nullify }, index: false
    table.references :ad, foreign_key: { to_table: :crm_ads, on_delete: :nullify }, index: false
  end

  def add_delivery_fields(table)
    table.string :status, limit: 20, null: false, default: 'pending'
    table.string :skip_reason, limit: 40
    table.boolean :retryable, null: false, default: false
    table.integer :attempts, null: false, default: 0
    table.integer :http_status
    table.integer :error_code
    table.integer :error_subcode
    table.string :error_message, limit: 255
    table.string :fbtrace_id, limit: 64
    table.datetime :sent_at
  end

  def add_indexes(table)
    table.index [:account_id, :event_id], unique: true
    table.index [:account_id, :created_at]
    table.index [:status, :updated_at]
  end
end
