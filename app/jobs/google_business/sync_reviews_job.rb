# Reads the reviews of one account (GoogleBusiness::ReviewSync), one reading at a
# time per account. Then the AI writes for what is new, in the profiles that use it.
class GoogleBusiness::SyncReviewsJob < MutexApplicationJob
  queue_as :low

  # Another reading is going on, maybe without the profiles chosen just now.
  retry_on(LockAcquisitionError, wait: 1.minute, attempts: 5) { nil }

  LOCK_TIMEOUT = GoogleBusiness::ReviewSync::TIME_LIMIT + 5.minutes

  def perform(connection_id, full: false)
    connection = GoogleBusinessConnection.find_by(id: connection_id)
    return unless connection&.account&.active?

    with_lock("GOOGLE_BUSINESS_REVIEW_SYNC::#{connection_id}", LOCK_TIMEOUT) do
      I18n.with_locale(connection.account.locale || I18n.default_locale) { GoogleBusiness::ReviewSync.new(connection, full: full).perform }
    end
    account_id = connection.account_id
    GoogleBusiness::SuggestRepliesJob.perform_later(account_id) if GoogleBusinessReview.new_for_ai.exists?(account_id: account_id)
  end
end
