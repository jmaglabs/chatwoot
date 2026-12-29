# The AI in the reviews of Google Business.
#
# google_business_profiles.ai_mode: 'off' (as it comes), 'suggest' (the AI writes
# and a person approves) or 'auto' (it also answers good reviews by itself).
# ai_since is when the mode was chosen: reviews from before it are old ones.
# google_business_review_suggestions: what the AI wrote for one review. It goes
# away with the review, so it also lasts 30 days at most.
# google_business_reviews.replied_by_ai: nobody approved that answer.
# Only adds: no row that exists today changes.
class CreateGoogleBusinessReviewSuggestions < ActiveRecord::Migration[8.0]
  def change
    change_table :google_business_profiles, bulk: true do |t|
      t.string :ai_mode, limit: 20, null: false, default: 'off'
      t.text :ai_instructions
      t.datetime :ai_since
    end
    add_column :google_business_reviews, :replied_by_ai, :boolean, null: false, default: false
    create_suggestions
  end

  private

  def create_suggestions
    create_table :google_business_review_suggestions do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :google_business_review, null: false, foreign_key: { on_delete: :cascade },
                                            index: { unique: true, name: 'index_google_business_review_suggestions_on_review_id' }
      t.string :status, limit: 20, null: false
      t.string :category, limit: 20
      t.text :text
      t.string :error_code, limit: 60
      t.timestamps
      t.index [:account_id, :status]
    end
  end
end
