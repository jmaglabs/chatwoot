# Somebody answered a Google review, edited the answer or deleted it (activity log).
# approved: a person sent what the AI had written. refused: did not want it.
# ai_replied: the AI answered by itself (without a user).
# confirmed: false when Google did not say whether it took it.
class GoogleBusinessReviewEvent < ApplicationRecord
  KINDS = %w[replied edited deleted approved refused ai_replied].freeze

  belongs_to :account
  belongs_to :user, optional: true

  validates :kind, inclusion: { in: KINDS }
  validates :profile_title, presence: true
end
