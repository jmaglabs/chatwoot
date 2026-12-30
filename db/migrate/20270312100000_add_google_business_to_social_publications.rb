# A post made here may also go to a Google Business profile: its target is an inbox or a profile, never both. google_post
# keeps what only Google has: the kind (update, event or offer), the button, the dates and the coupon.
class AddGoogleBusinessToSocialPublications < ActiveRecord::Migration[7.1]
  CHECK = 'social_publication_targets_one_network'.freeze

  def up
    change_column_null :social_publication_targets, :inbox_id, true
    add_reference :social_publication_targets, :google_business_profile, foreign_key: { on_delete: :cascade }
    add_index :social_publication_targets, [:publication_id, :google_business_profile_id], unique: true,
                                                                                           name: 'index_social_publication_targets_on_google_profile'
    add_check_constraint :social_publication_targets, 'num_nonnulls(inbox_id, google_business_profile_id) = 1', name: CHECK
    add_column :social_publications, :google_post, :jsonb, null: false, default: {}
  end

  # The posts to Google are forgotten here. What is out stays on Google.
  def down
    execute 'DELETE FROM social_publication_targets WHERE inbox_id IS NULL'
    remove_column :social_publications, :google_post
    remove_check_constraint :social_publication_targets, name: CHECK
    remove_index :social_publication_targets, name: 'index_social_publication_targets_on_google_profile'
    remove_reference :social_publication_targets, :google_business_profile, foreign_key: true
    change_column_null :social_publication_targets, :inbox_id, false
  end
end
