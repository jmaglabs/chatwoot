# The reviews of the page Google Business > Avaliações.
class GoogleBusinessReviewPresenter
  INCLUDES = [:google_business_profile, :replied_by, :suggestion].freeze

  pattr_initialize :review

  def self.profile(profile)
    {
      **profile.slice(:id, :title, :address, :total_review_count).symbolize_keys,
      average_rating: profile.average_rating&.to_f,
      synced_at: profile.reviews_synced_at&.to_i, error: profile.reviews_error
    }
  end

  def payload
    {
      **review.slice(:id, :rating, :comment, :reviewer_name, :version).symbolize_keys,
      profile_id: review.google_business_profile_id, profile_title: review.google_business_profile.title,
      reviewed_at: review.reviewed_at.to_i, updated_at: review.review_updated_at.to_i,
      negative: review.negative?, awaiting_reply: review.awaiting_reply?, reply: reply, suggestion: suggestion
    }
  end

  private

  def reply
    return if review.reply_text.nil?

    { text: review.reply_text, state: review.reply_state, violation: review.reply_violation, at: review.replied_at&.to_i,
      user_name: review.replied_by&.available_name, by_ai: review.replied_by_ai }
  end

  # What the AI wrote, while somebody has to decide. error: why it did not go out, when it was Google.
  def suggestion
    saved = review.suggestion
    return unless saved&.pending? && review.awaiting_reply?

    { **saved.slice(:status, :category, :text, :error_code).symbolize_keys,
      error: saved.error_code && I18n.t("google_business.errors.#{saved.error_code}", default: nil) }
  end
end
