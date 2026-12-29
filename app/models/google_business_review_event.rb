# Somebody answered a Google review, edited the answer or deleted it (activity log).
# confirmed: false when Google did not say whether it took it.
class GoogleBusinessReviewEvent < ApplicationRecord
  KINDS = %w[replied edited deleted].freeze

  belongs_to :account
  belongs_to :user, optional: true

  validates :kind, inclusion: { in: KINDS }
  validates :profile_title, presence: true
end
