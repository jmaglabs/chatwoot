# Saves what Google showed of the reviews of one profile. Everything that reads
# reviews goes through here (GoogleBusiness::ReviewSync, GoogleBusiness::ReviewReply).
class GoogleBusiness::ReviewRecorder
  RATINGS = { 'ONE' => 1, 'TWO' => 2, 'THREE' => 3, 'FOUR' => 4, 'FIVE' => 5 }.freeze

  # How many rows are new or changed, and the ones that just turned negative.
  attr_reader :changes, :new_negatives

  # read_at: just before asking Google. A later time would let an old page win
  # over what was read or answered in the meantime.
  def initialize(profile, read_at:)
    @profile = profile
    @read_at = read_at
    @changes = 0
    @new_negatives = []
  end

  # reviews: as they come from GoogleBusiness::Client. Raises RecordNotFound when
  # somebody left the profile in the meantime.
  def record(reviews)
    valid = reviews.grep(Hash).select { |data| data['reviewId'].present? && data['createTime'].present? }.uniq { |data| data['reviewId'] }
    @profile.with_lock do
      saved = @profile.reviews.where(external_id: valid.pluck('reviewId')).index_by(&:external_id)
      valid.each { |data| save(saved[data['reviewId']] || new_review(data['reviewId']), data) }
    end
  end

  # What Google said of the review, without saving it.
  def assign(review, data)
    review.assign_attributes(content(data))
    assign_reply(review, data['reviewReply'])
  end

  private

  def new_review(external_id)
    @profile.reviews.new(external_id: external_id, account_id: @profile.account_id)
  end

  def save(review, data)
    # Read again or answered from here while Google was preparing this older page.
    return if review.synced_at && review.synced_at > @read_at

    assign(review, data)
    if review.changed?
      @changes += 1
      outdate_suggestion(review)
      @new_negatives << review if turned_negative?(review)
    end
    review.update!(synced_at: @read_at)
  end

  # Written for what the customer said before.
  def outdate_suggestion(review)
    review.suggestion&.update!(status: 'outdated') if review.persisted? && (review.rating_changed? || review.comment_changed?)
  end

  def content(data)
    reviewer = data['reviewer'].is_a?(Hash) ? data['reviewer'] : {}
    {
      reviewer_name: (text(reviewer['displayName'])&.truncate(255) unless reviewer['isAnonymous']),
      rating: RATINGS[data['starRating']],
      comment: text(data['comment']),
      reviewed_at: Time.zone.parse(data['createTime']),
      review_updated_at: Time.zone.parse(data['updateTime'].presence || data['createTime'])
    }
  end

  # The reading of one review comes without the state, so the known one stays
  # while the answer is the same.
  def assign_reply(review, reply)
    reply = {} unless reply.is_a?(Hash)
    review.assign_attributes(reply_text: text(reply['comment']), replied_at: reply['updateTime'].presence && Time.zone.parse(reply['updateTime']))
    # Written again outside of here, or deleted.
    review.assign_attributes(reply_state: nil, reply_violation: nil, replied_by_id: nil, replied_by_ai: false) if review.reply_text_changed?
    state = reply['reviewReplyState'].to_s.downcase
    return unless GoogleBusinessReview::REPLY_STATES.include?(state)

    review.assign_attributes(reply_state: state, reply_violation: (reply['policyViolation'].presence&.truncate(100) if state == 'rejected'))
  end

  def turned_negative?(review)
    review.negative? && review.awaiting_reply? && (review.new_record? || !GoogleBusinessReview::NEGATIVE.cover?(review.rating_was))
  end

  # The database takes no null character.
  def text(value)
    value.to_s.delete("\u0000").strip.presence
  end
end
