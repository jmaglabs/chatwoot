class CreateContactBlacklist < ActiveRecord::Migration[7.1]
  def change
    create_table :contact_blacklist_entries do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      # The entry outlives the contact, so that the same person created again stays blocked.
      t.references :contact, foreign_key: { on_delete: :nullify }, index: { unique: true }
      t.references :created_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.string :reason, limit: 500
      t.timestamps
      t.index [:account_id, :created_at]
    end

    create_table :contact_blacklist_identities do |t| # rubocop:disable Rails/CreateTableWithTimestamps
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :contact_blacklist_entry, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :digest, limit: 64, null: false
      t.index [:contact_blacklist_entry_id, :digest], unique: true, name: 'index_contact_blacklist_identities_on_entry_and_digest'
      t.index [:account_id, :digest]
    end
  end
end
