# Reads one review again, after an answer that Google did not confirm.
class GoogleBusiness::RefreshReviewJob < ApplicationJob
  queue_as :low

  def perform(review_id)
    review = GoogleBusinessReview.find_by(id: review_id)
    connection = review&.google_business_profile&.google_business_connection
    return unless connection&.ready?

    recorder = GoogleBusiness::ReviewRecorder.new(review.google_business_profile, read_at: Time.current)
    data = GoogleBusiness::Client.new(connection.refresh_token).review(review.google_path)
    recorder.record([data.merge('reviewId' => review.external_id)])
    GoogleBusinessReview.broadcast(review.account)
  rescue GoogleBusiness::Error => e
    # The next reading of the profile tries again.
    Rails.logger.warn("[GoogleBusiness] review #{review_id} not read again (#{e.reason})")
  end
end
