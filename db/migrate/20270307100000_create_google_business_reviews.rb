# The reviews of the Google Business profiles an account uses.
#
# google_business_reviews: a copy for at most 30 days, the most Google allows
# (Internal::PruneGoogleBusinessReviewsJob). It is not linked to a contact.
# google_business_review_events: who answered, edited or deleted an answer, for
# the activity log. No text and no name of who reviewed.
# The new columns say whether the profiles were checked with the current login
# and how the last reading went.
# Only adds: no row that exists today changes.
class CreateGoogleBusinessReviews < ActiveRecord::Migration[8.0]
  def change
    add_column :google_business_connections, :profiles_checked_at, :datetime
    add_profile_columns
    create_reviews
    create_events
  end

  private

  def add_profile_columns
    change_table :google_business_profiles, bulk: true do |t|
      t.datetime :lost_at
      t.datetime :reviews_synced_at
      t.datetime :reviews_full_sync_at
      t.string :reviews_error, limit: 255
      t.decimal :average_rating, precision: 3, scale: 2
      t.integer :total_review_count
    end
  end

  def create_reviews
    create_table :google_business_reviews do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :google_business_profile, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :external_id, null: false
      t.string :reviewer_name
      t.integer :rating, limit: 2
      t.text :comment
      t.datetime :reviewed_at, null: false
      t.datetime :review_updated_at, null: false
      add_reply_columns(t)
      t.datetime :synced_at, null: false, index: true
      t.timestamps
      t.index [:google_business_profile_id, :external_id], unique: true, name: 'index_google_business_reviews_on_profile_and_external_id'
      t.index [:account_id, :review_updated_at]
    end
  end

  def add_reply_columns(table)
    table.text :reply_text
    table.datetime :replied_at
    table.string :reply_state, limit: 20
    table.string :reply_violation, limit: 100
    table.references :replied_by, foreign_key: { to_table: :users, on_delete: :nullify }
  end

  def create_events
    create_table :google_business_review_events do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :user, foreign_key: { on_delete: :nullify }
      t.string :kind, limit: 20, null: false
      t.boolean :confirmed, null: false, default: true
      t.string :profile_title, null: false
      t.datetime :created_at, null: false
      t.index [:account_id, :created_at]
    end
  end
end
