# A Google Business Profile that an account uses: one connection of the account in Conexões,
# with its own settings. A profile is in one account only (unique index), otherwise two
# customers would answer the same reviews.
#
# google_account_name ('accounts/1') is needed with location_name ('locations/2')
# to read the reviews: Google keeps them under accounts/1/locations/2/reviews.
#
# lost_at: the login that is connected now does not reach it. It stays chosen,
# without being read or answered, until an administrator decides.
#
# ai_mode: what the AI does with the new reviews (ai_since on). 'off' until an
# administrator turns it on; 'suggest' writes and waits for a person; 'auto' also
# answers the good ones by itself (GoogleBusiness::SuggestedReply).
class GoogleBusinessProfile < ApplicationRecord
  logs_activity name: :title, only: %i[ai_mode ai_instructions]

  AI_MODES = %w[off suggest auto].freeze
  MAX_INSTRUCTIONS = 4_000

  belongs_to :account
  belongs_to :google_business_connection
  has_many :reviews, class_name: 'GoogleBusinessReview', dependent: :delete_all
  has_many :social_publication_targets, dependent: :delete_all

  validates :google_account_name, :location_name, :title, presence: true
  validates :ai_mode, inclusion: { in: AI_MODES }
  validates :ai_instructions, length: { maximum: MAX_INSTRUCTIONS }

  # The reviews from before stay with whoever chooses to prepare them.
  before_update -> { self.ai_since = Time.current }, if: :ai_mode_changed?

  scope :reachable, -> { where(lost_at: nil) }
  scope :with_ai, -> { where.not(ai_mode: 'off') }

  def google_path
    "#{google_account_name}/#{location_name}"
  end

  # Removes only this profile, with the copies of its reviews. Changes nothing in Google. Its
  # login goes too when no other profile uses it.
  def leave!
    google_business_connection.with_lock do
      destroy!
      google_business_connection.leave!
    end
  end

  # Whether its login reaches it now.
  def working?
    lost_at.nil? && google_business_connection.ready?
  end
end
