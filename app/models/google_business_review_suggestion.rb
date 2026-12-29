# What the AI wrote to answer one Google review (GoogleBusiness::ReplyWriter). Each
# review is written once: the row stays after the decision, so that the AI is not
# asked (and paid) again. It goes away with the review.
#
#   waiting      somebody has to approve it
#   failed       the AI left it without a text (error_code): a person writes
#   refused      somebody did not want it
#   outdated     the customer changed the review: it may be written again
#   unconfirmed  sent, but Google did not say whether it took it
#   published    it is on Google
class GoogleBusinessReviewSuggestion < ApplicationRecord
  STATUSES = %w[waiting failed refused outdated unconfirmed published].freeze
  # In the queue of the page, as long as the review has no answer.
  PENDING = %w[waiting failed unconfirmed].freeze
  CATEGORIES = %w[positive criticism intolerance question].freeze

  belongs_to :account
  belongs_to :google_business_review

  validates :google_business_review_id, uniqueness: true
  validates :status, inclusion: { in: STATUSES }
  validates :category, inclusion: { in: CATEGORIES }, allow_nil: true
  # Google counts bytes (GoogleBusiness::ReviewReply::MAX_BYTES).
  validates :text, length: { maximum: GoogleBusiness::ReviewReply::MAX_BYTES }

  scope :pending, -> { where(status: PENDING) }

  def pending?
    PENDING.include?(status)
  end

  # false when somebody decided before. Raises :reply_busy while it is being sent: it is
  # 'unconfirmed' then too, but Google may still take it.
  def refuse!(user)
    GoogleBusiness::ReviewReply.exclusively(google_business_review) do
      with_lock do
        next false unless pending?

        update!(status: 'refused')
        GoogleBusinessReviewEvent.create!(account_id: account_id, user: user, kind: 'refused',
                                          profile_title: google_business_review.google_business_profile.title)
        true
      end
    end
  end
end
