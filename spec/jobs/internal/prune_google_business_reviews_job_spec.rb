require 'rails_helper'

RSpec.describe Internal::PruneGoogleBusinessReviewsJob do
  it 'deletes the copies that Google did not renew before its limit of 30 days' do
    profile = create(:google_business_profile, reviews_synced_at: 29.days.ago - 1.hour, average_rating: 4.5, total_review_count: 2)
    recent = create(:google_business_review, google_business_profile: profile, synced_at: 28.days.ago)
    create(:google_business_review, google_business_profile: profile, synced_at: 29.days.ago - 1.hour)

    described_class.perform_now

    expect(GoogleBusinessReview.all).to eq([recent])
    expect(profile.reload).to have_attributes(average_rating: nil, total_review_count: nil)
  end
end
