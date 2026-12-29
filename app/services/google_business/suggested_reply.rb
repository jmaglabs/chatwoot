# Writes the answer to one review with the AI and keeps it for a person to approve.
# With alone: true it also publishes, but only when the profile answers by itself, the
# rating is 4 or 5, the AI says that the review is only praise and nothing was written
# for it before. Everything else, and every failure, waits for a person.
class GoogleBusiness::SuggestedReply
  GOOD = (4..5)
  # Longer than one call with its reserves.
  LOCK_FOR = 5.minutes
  # About the account or the moment, not about this review: it is written later.
  TRY_LATER = %w[rate_limited].freeze

  def self.try_later?(result)
    result.stops_reading? || TRY_LATER.include?(result.error_code)
  end

  def initialize(review, alone: false)
    @review = review
    @alone = alone
  end

  # The Crm::Ai::Result of the call, or nil when there was nothing to write.
  def perform
    result = nil
    Redis::LockManager.new.with_lock("GOOGLE_BUSINESS_REVIEW_SUGGESTION::#{@review.id}", LOCK_FOR) do
      result = write if GoogleBusinessReview.without_suggestion.exists?(@review.id)
    end
    result
  rescue ActiveRecord::RecordNotFound
    # It left Google, or somebody left the profile, while the AI was writing.
    result
  end

  private

  def write
    first_time = @review.reload.suggestion.nil?
    @version = @review.version
    answer = GoogleBusiness::ReplyWriter.new(@review).perform
    return answer.result if self.class.try_later?(answer.result)

    suggestion = keep(answer)
    publish(suggestion) if first_time && suggestion.status == 'waiting' && alone?(answer)
    answer.result
  end

  def keep(answer)
    @review.with_lock do
      suggestion = @review.suggestion || @review.build_suggestion(account_id: @review.account_id)
      # A text that cannot be saved still counts as tried: the AI is not asked (and paid) again.
      suggestion.update(status: status_of(answer), category: answer.category, text: answer.text, error_code: answer.error_code) ||
        suggestion.update!(status: 'failed', category: nil, text: nil, error_code: 'internal')
      suggestion
    end
  end

  def status_of(answer)
    return 'outdated' if @review.version != @version

    answer.text ? 'waiting' : 'failed'
  end

  def alone?(answer)
    @alone && answer.harmless? && GOOD.cover?(@review.rating) && @review.google_business_profile.reload.ai_mode == 'auto'
  end

  # ReviewReply reads the review again and never writes over an answer. When it does not
  # go out, the reason stays with the suggestion.
  def publish(suggestion)
    GoogleBusiness::ReviewReply.new(@review, user: nil, version: @version).publish(suggestion.text, as: 'ai_replied')
  rescue GoogleBusiness::Error => e
    GoogleBusinessReviewSuggestion.find_by(id: suggestion.id, status: 'waiting')&.update!(error_code: e.reason)
  end
end
