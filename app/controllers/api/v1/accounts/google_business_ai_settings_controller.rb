# What the AI does with the reviews of one Google Business profile. Administrators only.
#
# PATCH .../google_business_connection/ai_settings/:profile_id { ai_mode:, ai_instructions: }
class Api::V1::Accounts::GoogleBusinessAiSettingsController < Api::V1::Accounts::BaseController
  def update
    @connection = GoogleBusinessConnection.for(Current.account)
    authorize @connection, :update?
    @connection.profiles.find(params[:id]).update!(settings_params)
    GoogleBusinessReview.broadcast(Current.account)
    render 'api/v1/accounts/google_business_connections/show'
  end

  private

  def settings_params
    params.permit(:ai_mode, :ai_instructions)
  end
end
