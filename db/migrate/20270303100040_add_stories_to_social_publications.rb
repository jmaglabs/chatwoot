class AddStoriesToSocialPublications < ActiveRecord::Migration[7.1]
  # Stories go out like the posts. The automatic ones come from rules: which days, at what times and from which files.
  def change
    create_rules
    create_rule_inboxes
    change_publications
    create_slots
  end

  private

  def create_rules
    create_table :social_story_rules do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }
      t.references :created_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.string :name, null: false
      t.boolean :active, null: false, default: true
      # One of them: always the same file, or each time another one of the collection.
      t.references :file, foreign_key: { to_table: :social_media_files, on_delete: :nullify }
      t.references :collection, foreign_key: { to_table: :social_media_collections, on_delete: :nullify }
      t.string :image_format, limit: 10, null: false, default: 'whole'
      t.string :mentions, array: true, null: false, default: []
      t.integer :weekdays, array: true, null: false, default: []
      t.string :times, array: true, null: false, default: []
      # Up to when its times were already looked at.
      t.datetime :checked_at, null: false
      t.timestamps
    end
  end

  def create_rule_inboxes
    create_table :social_story_rule_inboxes do |t|
      t.references :rule, null: false, index: false, foreign_key: { to_table: :social_story_rules, on_delete: :cascade }
      t.references :inbox, null: false, foreign_key: { on_delete: :cascade }
      t.datetime :created_at, null: false
    end
    add_index :social_story_rule_inboxes, [:rule_id, :inbox_id], unique: true
  end

  def change_publications
    change_table :social_publications, bulk: true do |t|
      t.string :kind, limit: 5, null: false, default: 'post'
      t.string :mentions, array: true, null: false, default: []
      t.references :story_rule, foreign_key: { on_delete: :nullify, to_table: :social_story_rules }
    end
  end

  # One row for each time of a rule, so the same one never goes out twice.
  def create_slots
    create_table :social_story_slots do |t|
      t.references :rule, null: false, index: false, foreign_key: { to_table: :social_story_rules, on_delete: :cascade }
      t.references :publication, foreign_key: { to_table: :social_publications, on_delete: :nullify }
      t.datetime :runs_at, null: false
      t.string :error_kind, limit: 30
      t.text :error_detail
      t.datetime :created_at, null: false
    end
    add_index :social_story_slots, [:rule_id, :runs_at], unique: true
  end
end
