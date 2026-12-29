# The public answer to a review on Google: writes, edits or deletes it.
#
# Always reads the review again first: nothing is sent when it is not what the
# person was looking at (`version`, see GoogleBusinessReview#version) or when
# somebody already answered on Google. Sends once. When Google does not say if it
# took the answer, reads it once more; without a sure answer, says so
# (:reply_unconfirmed) and never sends again by itself.
class GoogleBusiness::ReviewReply
  # The limit of Google, in bytes.
  MAX_BYTES = 4096
  # Longer than one request of the screen.
  LOCK_FOR = 30.seconds

  def initialize(review, user:, version:)
    @review = review
    @user = user
    @version = version
    @profile = review.google_business_profile
    @connection = @profile.google_business_connection
    @token = @connection.refresh_token
  end

  def publish(text)
    text = validated(text)
    change('replied', text) { refuse(:already_replied) unless @review.awaiting_reply? }
  end

  def edit(text)
    text = validated(text)
    change('edited', text) { refuse(:no_reply) if @review.reply_text.nil? }
  end

  def remove
    change('deleted', nil) { refuse(:no_reply) if @review.reply_text.nil? }
  end

  private

  def refuse(reason)
    raise GoogleBusiness::Error, reason
  end

  def validated(text)
    # The database takes no null character: it would fail after sending.
    text = text.to_s.delete("\u0000").strip
    refuse(:reply_blank) if text.blank?
    refuse(:reply_too_long) if text.bytesize > MAX_BYTES
    text
  end

  def change(kind, text)
    refuse(:profiles_unchecked) if @connection.profiles_to_check?
    refuse(:token_required) unless @connection.ready?

    ours = Redis::LockManager.new.with_lock("GOOGLE_BUSINESS_REVIEW_REPLY::#{@review.id}", LOCK_FOR) do
      read_again
      refuse(:review_changed) if @review.version != @version
      yield
      send_once(kind, text)
    end
    refuse(:reply_busy) unless ours
    GoogleBusinessReview.broadcast(@review.account)
    @review
  rescue GoogleBusiness::Error => e
    @connection.refuse_token!(@token, e.message) if e.login?
    raise
  end

  def read_again
    recorder = GoogleBusiness::ReviewRecorder.new(@profile, read_at: Time.current)
    data = client.review(@review.google_path)
    refuse(:unreachable) if data['createTime'].blank?

    recorder.record([data.merge('reviewId' => @review.external_id)])
    @review.reload
  rescue GoogleBusiness::Error => e
    @review.destroy! if e.reason == :review_gone
    raise
  end

  # The event is there before the answer goes, so that the activity log has it
  # even if this process dies in the middle.
  def send_once(kind, text)
    event = GoogleBusinessReviewEvent.create!(account_id: @review.account_id, profile_title: @profile.title, user: @user, kind: kind,
                                              confirmed: false)
    answer = write(text)
    event.update!(confirmed: true)
    save(text, answer)
  rescue GoogleBusiness::Error => e
    # Every other error is a no of Google, or came before sending.
    event.destroy! unless e.reason == :reply_unconfirmed
    raise
  end

  def write(text)
    text ? client.reply(@review.google_path, text) : client.delete_reply(@review.google_path)
  rescue GoogleBusiness::Error => e
    raise unless e.reason == :unreachable
    return {} if landed?(text)

    GoogleBusiness::RefreshReviewJob.set(wait: 1.minute).perform_later(@review.id)
    refuse(:reply_unconfirmed)
  end

  def landed?(text)
    data = client.review(@review.google_path)
    data['createTime'].present? && data.dig('reviewReply', 'comment').to_s.squish == text.to_s.squish
  rescue GoogleBusiness::Error
    false
  end

  def save(text, answer)
    state = answer['reviewReplyState'].to_s.downcase
    @profile.with_lock do
      @review.update!(
        reply_text: text, replied_at: (Time.current if text), replied_by: (@user if text), synced_at: Time.current, reply_violation: nil,
        reply_state: (state if text && GoogleBusinessReview::REPLY_STATES.include?(state))
      )
    end
  end

  def client
    @client ||= GoogleBusiness::Client.new(@token)
  end
end
