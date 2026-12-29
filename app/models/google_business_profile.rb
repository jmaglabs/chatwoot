# A Google Business Profile that an account uses. A profile is in one account
# only (unique index), otherwise two customers would answer the same reviews.
#
# google_account_name ('accounts/1') is needed with location_name ('locations/2')
# to read the reviews: Google keeps them under accounts/1/locations/2/reviews.
#
# lost_at: the login that is connected now does not reach it. It stays chosen,
# without being read or answered, until an administrator decides.
class GoogleBusinessProfile < ApplicationRecord
  belongs_to :account
  belongs_to :google_business_connection
  has_many :reviews, class_name: 'GoogleBusinessReview', dependent: :delete_all

  validates :google_account_name, :location_name, :title, presence: true

  scope :reachable, -> { where(lost_at: nil) }

  def google_path
    "#{google_account_name}/#{location_name}"
  end
end
