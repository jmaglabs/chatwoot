class CreateSocialPublications < ActiveRecord::Migration[7.1]
  # Posts made here for Instagram and Facebook: drafts, scheduled and what is on its way to each network.
  def change
    create_publications
    create_publication_files
    create_publication_targets
  end

  private

  def create_publications
    create_table :social_publications do |t|
      t.references :account, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.references :created_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.uuid :request_id, null: false
      t.text :caption
      t.text :link
      t.string :image_format, limit: 10, null: false, default: 'original'
      t.string :status, limit: 12, null: false, default: 'draft'
      t.datetime :scheduled_at
      t.timestamps
    end
    add_index :social_publications, [:account_id, :status, :scheduled_at]
    add_index :social_publications, [:account_id, :request_id], unique: true
    add_index :social_publications, :scheduled_at, where: "status = 'scheduled'", name: 'index_social_publications_due'
  end

  def create_publication_files
    create_table :social_publication_files do |t|
      t.references :publication, null: false, index: false, foreign_key: { to_table: :social_publications, on_delete: :cascade }
      t.references :file, null: false, foreign_key: { to_table: :social_media_files, on_delete: :cascade }
      t.integer :position, null: false
      t.datetime :created_at, null: false
    end
    add_index :social_publication_files, [:publication_id, :position], unique: true
  end

  def create_publication_targets
    create_table :social_publication_targets do |t|
      t.references :publication, null: false, index: false, foreign_key: { to_table: :social_publications, on_delete: :cascade }
      t.references :inbox, null: false, foreign_key: { on_delete: :cascade }
      t.string :status, limit: 12, null: false, default: 'waiting'
      # Where the sending is, so it goes on (and never sends again) after a lost answer or a restart.
      t.string :step, limit: 12
      t.datetime :step_at
      t.string :container_id
      t.string :child_ids, array: true, null: false, default: []
      t.integer :attempts, null: false, default: 0
      t.datetime :next_attempt_at
      t.uuid :lock_token
      t.datetime :locked_until
      add_result(t)
      t.timestamps
    end
    add_index :social_publication_targets, [:publication_id, :inbox_id], unique: true
    add_index :social_publication_targets, :next_attempt_at, where: "status = 'publishing'", name: 'index_social_publication_targets_due'
  end

  def add_result(table)
    table.string :external_id
    table.text :permalink
    table.datetime :published_at
    table.string :error_kind, limit: 30
    table.text :error_detail
  end
end
