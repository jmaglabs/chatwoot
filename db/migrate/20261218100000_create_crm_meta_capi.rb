# Meta Conversions API (CAPI) per account, phase 1, connection part.
#
# crm_meta_connections: one row per account. The account pastes its own token
# (encrypted, never returned to the dashboard), accepts the data terms and
# turns the sending on. Nothing is sent to Meta from this table alone.
# crm_meta_datasets: the Meta dataset of each WhatsApp inbox (the WABA comes
# from the inbox itself, so it is not copied here).
class CreateCrmMetaCapi < ActiveRecord::Migration[8.0]
  def change
    create_connections
    create_datasets
  end

  private

  def create_connections
    create_table :crm_meta_connections do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.boolean :enabled, null: false, default: false
      t.text :access_token
      t.string :token_status, limit: 30, null: false, default: 'missing'
      t.string :token_error, limit: 255
      t.datetime :token_checked_at
      t.string :test_event_code, limit: 64
      t.boolean :test_mode, null: false, default: false
      t.boolean :ldu_enabled, null: false, default: false
      t.string :currency, limit: 3, null: false, default: 'BRL'
      t.string :terms_version, limit: 20
      t.datetime :terms_accepted_at
      t.references :terms_accepted_by, foreign_key: { to_table: :users, on_delete: :nullify }, index: false
      t.datetime :last_test_at
      t.string :last_test_status, limit: 20
      t.string :last_test_message, limit: 255
      t.timestamps
    end
  end

  def create_datasets
    create_table :crm_meta_datasets do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }
      t.references :inbox, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.string :dataset_id, limit: 32
      t.string :page_id, limit: 32
      t.boolean :enabled, null: false, default: true
      t.datetime :linked_at
      t.timestamps
    end
  end
end
