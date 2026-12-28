class CreateSocialMediaLibrary < ActiveRecord::Migration[7.1]
  # "Biblioteca" of the social networks: photos and videos of the account, grouped in collections.
  def change
    create_files
    create_collections
    create_collection_items
  end

  private

  def create_files
    create_table :social_media_files do |t|
      t.references :account, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.references :created_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.string :name, null: false
      t.string :kind, limit: 10, null: false
      t.bigint :byte_size, null: false
      t.integer :width
      t.integer :height
      t.integer :duration_ms
      t.timestamps
    end
    add_index :social_media_files, [:account_id, :created_at]
  end

  def create_collections
    create_table :social_media_collections do |t|
      t.references :account, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.string :name, limit: 80, null: false
      t.timestamps
    end
    add_index :social_media_collections, 'account_id, lower(name)', unique: true, name: 'index_social_media_collections_on_account_and_name'
  end

  def create_collection_items
    create_table :social_media_collection_items do |t|
      t.references :collection, null: false, index: false, foreign_key: { to_table: :social_media_collections, on_delete: :cascade }
      t.references :file, null: false, foreign_key: { to_table: :social_media_files, on_delete: :cascade }
      t.datetime :created_at, null: false
    end
    add_index :social_media_collection_items, [:collection_id, :file_id], unique: true
  end
end
