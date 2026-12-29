# A Google Business Profile that an account uses. A profile is in one account
# only (unique index), otherwise two customers would answer the same reviews.
#
# google_account_name ('accounts/1') is needed with location_name ('locations/2')
# to read the reviews: Google keeps them under accounts/1/locations/2/reviews.
class GoogleBusinessProfile < ApplicationRecord
  belongs_to :account
  belongs_to :google_business_connection

  validates :google_account_name, :location_name, :title, presence: true
end
