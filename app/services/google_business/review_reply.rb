# The public answer to a review on Google: writes, edits or deletes it.
#
# Always reads the review again first: nothing is sent when it is not what the
# person was looking at (`version`, see GoogleBusinessReview#version) or when
# somebody already answered on Google. Sends once. When Google does not say if it
# took the answer, reads it once more; without a sure answer, says so
# (:reply_unconfirmed) and never sends again by itself.
#
# What the AI wrote goes out here too: `as` says who decided it ('approved' by the
# user, or 'ai_replied' by nobody). A suggestion of the review follows what happened.
class GoogleBusiness::ReviewReply
  # The limit of Google, in bytes.
  MAX_BYTES = 4096
  # Longer than one request of the screen.
  LOCK_FOR = 30.seconds

  # One decision about a review at a time, whoever takes it: while an answer is on its way
  # to Google nobody can send another one or refuse the suggestion. The value of the block.
  def self.exclusively(review)
    value = nil
    ours = Redis::LockManager.new.with_lock("GOOGLE_BUSINESS_REVIEW_REPLY::#{review.id}", LOCK_FOR) { value = yield }
    raise GoogleBusiness::Error, :reply_busy unless ours

    value
  end

  def initialize(review, user:, version:)
    @review = review
    @user = user
    @version = version
    @profile = review.google_business_profile
    @connection = @profile.google_business_connection
    @token = @connection.refresh_token
  end

  def publish(text, as: 'replied')
    text = validated(text)
    change(as, text) do
      refuse(:already_replied) unless @review.awaiting_reply?
      refuse(:suggestion_decided) unless as == 'replied' || @review.suggestion&.pending?
    end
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

    self.class.exclusively(@review) do
      read_again
      yield
      send_once(kind, text)
    end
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
    refuse(:review_changed) if @review.reload.version != @version

    # Another reading may have saved the review in the meantime, and then the
    # recorder keeps that one. What Google said just now has to be the same too.
    recorder.assign(@review, data)
    refuse(:review_changed) if @review.version != @version
  rescue GoogleBusiness::Error => e
    @review.destroy! if e.reason == :review_gone
    raise
  end

  # The event is there before the answer goes, so that the activity log has it
  # even if this process dies in the middle.
  def send_once(kind, text)
    event = GoogleBusinessReviewEvent.create!(account_id: @review.account_id, profile_title: @profile.title, user: @user, kind: kind,
                                              confirmed: false)
    suggestion = text && @review.suggestion
    before = suggestion&.slice(:status, :text)
    suggestion&.update!(status: 'unconfirmed', text: text)
    answer = write(text)
    event.update!(confirmed: true)
    save(kind, text, answer)
    suggestion&.update!(status: 'published', error_code: nil)
  rescue GoogleBusiness::Error => e
    # Every other error is a no of Google, or came before sending.
    unless e.reason == :reply_unconfirmed
      event.destroy!
      suggestion&.update!(before)
    end
    # Who opened the list meanwhile saw it on its way.
    GoogleBusinessReview.broadcast(@review.account)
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

  def save(kind, text, answer)
    state = answer['reviewReplyState'].to_s.downcase
    @profile.with_lock do
      @review.update!(
        reply_text: text, replied_at: (Time.current if text), replied_by: (@user if text), replied_by_ai: kind == 'ai_replied',
        synced_at: Time.current, reply_violation: nil,
        reply_state: (state if text && GoogleBusinessReview::REPLY_STATES.include?(state))
      )
    end
  end

  def client
    @client ||= GoogleBusiness::Client.new(@token)
  end
end
