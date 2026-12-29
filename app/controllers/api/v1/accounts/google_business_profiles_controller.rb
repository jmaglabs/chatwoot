# One Google Business profile of the account, which is one connection. Administrators only.
#
# PATCH  .../google_business_profiles/:id { ai_mode:, ai_instructions: }
# DELETE .../google_business_profiles/:id -> removes only this one, and its login when it was the last
class Api::V1::Accounts::GoogleBusinessProfilesController < Api::V1::Accounts::BaseController
  include GoogleBusinessConnectionsConcern

  before_action :fetch_profile

  def update
    @profile.update!(params.permit(:ai_mode, :ai_instructions))
    render_google_business
  end

  def destroy
    @profile.leave!
    render_google_business
  end

  private

  def fetch_profile
    @profile = google_business_profiles.find(params[:id])
  end
end
