# The reviews of the Google Business profiles, from the last reading, for who answers them (the page "Avaliações").
# The profiles their login no longer reaches stay out, as in the page.
#
#   awaiting, negative_awaiting, suggested
#                     right now: without an answer; of those, the ones with 1 to 3 stars; and the answers of the AI
#                     that wait for an OK
#   rating, total     what Google says of the profiles: the average of all the reviews and how many they are
#   new, replied      reviews written in the period, and how many of those have an answer by now
#   average           the average of the reviews of the period
#   response_seconds  the median time between the review and its answer
#   by_rating         { stars => reviews } of the period
#   latest            the newest ones
class Social::Overview::Reviews
  COLUMN = 'google_business_reviews.reviewed_at'.freeze
  # The opposite of GoogleBusinessReview.awaiting_reply.
  REPLIED = "google_business_reviews.reply_text IS NOT NULL AND COALESCE(google_business_reviews.reply_state, '') <> 'rejected'".freeze
  TIMED = "#{REPLIED} AND google_business_reviews.replied_at >= google_business_reviews.reviewed_at".freeze
  SECONDS = 'percentile_cont(0.5) WITHIN GROUP ' \
            '(ORDER BY EXTRACT(EPOCH FROM (google_business_reviews.replied_at - google_business_reviews.reviewed_at)))'.freeze
  STARS = (1..5)
  LATEST = 3
  COMMENT = 220

  def initialize(scope, span)
    @scope = scope
    @span = span
  end

  def perform
    { **waiting, **profiles_total, **totals, by_rating: by_rating, latest: latest }
  end

  private

  def profiles
    @profiles ||= @scope.google_profiles.select { |profile| profile.lost_at.nil? }
  end

  def reviews
    GoogleBusinessReview.where(account_id: @scope.account.id, google_business_profile_id: profiles.map(&:id))
  end

  def waiting
    negative = GoogleBusinessReview.sanitize_sql(['COUNT(*) FILTER (WHERE rating IN (?))', GoogleBusinessReview::NEGATIVE.to_a])
    awaiting, negative_awaiting = reviews.awaiting_reply.pick(Arel.sql('COUNT(*)'), Arel.sql(negative))
    { awaiting: awaiting, negative_awaiting: negative_awaiting, suggested: reviews.awaiting_reply.where(id: pending_suggestions).count }
  end

  # As GoogleBusinessReview.with_pending_suggestion, from the suggestions of the account, which are few.
  def pending_suggestions
    GoogleBusinessReviewSuggestion.pending.where(account_id: @scope.account.id).select(:google_business_review_id)
  end

  def profiles_total
    rated = profiles.select { |profile| profile.average_rating && profile.total_review_count.to_i.positive? }
    count = rated.sum(&:total_review_count)
    stars = rated.sum { |profile| profile.average_rating * profile.total_review_count }
    { rating: (count.zero? ? nil : (stars / count).round(2).to_f), total: profiles.sum { |profile| profile.total_review_count.to_i } }
  end

  def totals
    found = @span.compare(reviews, COLUMN, new: ['COUNT(*)'], replied: ['COUNT(*)', REPLIED], average: ['AVG(rating)'],
                                           response_seconds: [SECONDS, TIMED])
    {
      **found.slice(:new, :replied),
      average: found[:average].transform_values { |stars| stars&.round(2)&.to_f },
      response_seconds: found[:response_seconds].transform_values { |seconds| seconds&.round }
    }
  end

  def by_rating
    counts = reviews.where(reviewed_at: @span.current.times).group(:rating).count
    STARS.index_with { |stars| counts.fetch(stars, 0) }
  end

  def latest
    titles = profiles.to_h { |profile| [profile.id, profile.title] }
    reviews.order(reviewed_at: :desc, id: :desc).limit(LATEST).map do |review|
      {
        id: review.id, rating: review.rating, reviewer_name: review.reviewer_name,
        profile_id: review.google_business_profile_id, profile: titles[review.google_business_profile_id],
        comment: review.comment.to_s.truncate(COMMENT), reviewed_at: review.reviewed_at.to_i, replied: !review.awaiting_reply?
      }
    end
  end
end
