# The numbers of a profile, read on Google every time. Administrators only.
#
# GET .../google_business_profiles/:google_business_profile_id/performance { days: 7, 30 or 90 } -> GoogleBusiness::Performance#payload
# GET .../performance/keywords -> GoogleBusiness::Keywords#payload
class Api::V1::Accounts::GoogleBusinessPerformanceController < Api::V1::Accounts::BaseController
  include GoogleBusinessProfileCall

  def show
    days = params[:days].to_i.presence_in(GoogleBusiness::Performance::PERIODS) || 30
    render json: GoogleBusiness::Performance.new(google, @google_profile.location_name, days: days, today: today).payload
  end

  def keywords
    render json: GoogleBusiness::Keywords.new(google, @google_profile.location_name, today: today).payload
  end
end
