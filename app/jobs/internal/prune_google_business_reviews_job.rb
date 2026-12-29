# Google lets a copy of a review live for 30 days at most. A reading renews it
# every day; this deletes the ones of a login or a profile that stopped working.
class Internal::PruneGoogleBusinessReviewsJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform
    expired_at = GoogleBusinessReview::RETENTION.ago
    GoogleBusinessReview.where(synced_at: ...expired_at).in_batches(of: 1000).delete_all
    GoogleBusinessProfile.where(reviews_synced_at: ...expired_at).where.not(total_review_count: nil)
                         .find_each { |profile| profile.update!(average_rating: nil, total_review_count: nil) }
  end
end
