# Has the AI write for the reviews that just came to the profiles that use it
# (GoogleBusiness::SuggestedReply), after each reading. Each review is tried once. Stops at the
# first refusal that would be the same for the others: the reason is on the page of the reviews.
class GoogleBusiness::SuggestRepliesJob < MutexApplicationJob
  queue_as :low

  BATCH = 5
  # The other one is doing it.
  retry_on(LockAcquisitionError, wait: 1.minute, attempts: 1) { nil }

  LOCK_TIMEOUT = GoogleBusiness::SuggestedReply::LOCK_FOR * BATCH

  def perform(account_id)
    account = Account.active.find_by(id: account_id)
    return if account.nil? || GoogleBusiness::AiStatus.new(account).wait?

    more = false
    with_lock("GOOGLE_BUSINESS_REVIEW_SUGGESTIONS::#{account_id}", LOCK_TIMEOUT) do
      I18n.with_locale(account.locale || I18n.default_locale) { more = write(account) }
    end
    self.class.perform_later(account_id) if more
  end

  private

  # Whether there may be more to write.
  def write(account)
    reviews = GoogleBusinessReview.new_for_ai.where(account_id: account.id).order(:id).limit(BATCH).to_a
    stopped = reviews.any? do |review|
      result = GoogleBusiness::SuggestedReply.new(review, alone: review.new_on_google?).perform
      # Written by somebody else, or not at all: the next reading comes back to it.
      result.nil? || GoogleBusiness::SuggestedReply.try_later?(result)
    end
    GoogleBusinessReview.broadcast(account) if reviews.any?
    reviews.size == BATCH && !stopped
  end
end
