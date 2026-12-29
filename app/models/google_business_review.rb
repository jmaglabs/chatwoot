# A review of a Google Business profile, as Google showed it at synced_at.
#
# Google lets this copy live for 30 days at most, so every reading renews the
# rows and Internal::PruneGoogleBusinessReviewsJob deletes what was not renewed.
# What it says of who wrote it (public name and text) is not linked to a contact.
class GoogleBusinessReview < ApplicationRecord
  CABLE_EVENT = 'google_business_reviews.updated'.freeze
  RETENTION = 29.days
  # What needs somebody to look at it.
  NEGATIVE = (1..3)
  # After this an unanswered review is an old one: the AI only writes for it when an administrator asks.
  NEW_FOR = 2.days
  REPLY_STATES = %w[pending approved rejected].freeze

  belongs_to :account
  belongs_to :google_business_profile
  # Who answered, when the answer was written from here.
  belongs_to :replied_by, class_name: 'User', optional: true
  has_one :suggestion, class_name: 'GoogleBusinessReviewSuggestion', dependent: :delete

  validates :external_id, presence: true, uniqueness: { scope: :google_business_profile_id }
  validates :reply_state, inclusion: { in: REPLY_STATES }, allow_nil: true

  scope :shown, -> { where(google_business_profile_id: GoogleBusinessProfile.reachable.select(:id)) }
  # Nobody sees an answer that Google rejected.
  scope :awaiting_reply, -> { where(reply_text: nil).or(where(reply_state: 'rejected')) }
  scope :replied, -> { where.not(reply_text: nil).where(reply_state: [nil, 'pending', 'approved']) }
  scope :rejected, -> { where(reply_state: 'rejected') }
  # The AI may write for these. Not over an answer that Google rejected: that one takes a person.
  scope :without_suggestion, lambda {
    done = GoogleBusinessReviewSuggestion.where.not(status: 'outdated').select(:google_business_review_id)
    where(reply_text: nil).where.not(id: done)
  }
  # Came, or changed, after the AI was turned on in its profile.
  scope :new_for_ai, lambda {
    shown.without_suggestion.where(review_updated_at: NEW_FOR.ago..).joins(:google_business_profile).merge(GoogleBusinessProfile.with_ai)
         .where(arel_table[:review_updated_at].gt(GoogleBusinessProfile.arel_table[:ai_since]))
  }
  scope :with_pending_suggestion, -> { awaiting_reply.where(id: GoogleBusinessReviewSuggestion.pending.select(:google_business_review_id)) }
  scope :negative, -> { where(rating: NEGATIVE) }

  # Tells the open screens to read again. The reviews themselves go only through
  # the API, which checks who may see them.
  def self.broadcast(account, **data)
    tokens = User.where(id: account.account_users.allowed('attendance_view').select(:user_id)).pluck(:pubsub_token).compact
    return if tokens.empty?

    ActionCableBroadcastJob.perform_later(tokens, CABLE_EVENT, { account_id: account.id, **data })
  end

  def google_path
    "#{google_business_profile.google_path}/reviews/#{external_id}"
  end

  def awaiting_reply?
    reply_text.nil? || reply_state == 'rejected'
  end

  # Written by the customer after the AI was turned on, not only changed.
  def new_on_google?
    since = google_business_profile.ai_since
    since.present? && reviewed_at > since && reviewed_at > NEW_FOR.ago
  end

  def negative?
    NEGATIVE.cover?(rating)
  end

  # What the person was looking at when they answered.
  def version
    Digest::SHA256.hexdigest([rating, comment, reply_text].to_json).first(16)
  end
end
