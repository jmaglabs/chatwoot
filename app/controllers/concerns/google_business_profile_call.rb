# The actions that ask Google about one profile of the account. Administrators only.
module GoogleBusinessProfileCall
  extend ActiveSupport::Concern

  included do
    before_action :check_admin_authorization?
    before_action :fetch_google_profile

    rescue_from GoogleBusiness::Error do |error|
      @google_profile.google_business_connection.refuse_token!(@used_token, error.message) if error.login?
      render json: { message: error.message, code: error.reason }, status: :unprocessable_entity
    end
  end

  private

  def fetch_google_profile
    @google_profile = GoogleBusinessProfile.where(account_id: Current.account.id).find(params[:google_business_profile_id])
    raise GoogleBusiness::Error, :token_required unless @google_profile.working?
  end

  def google
    @google ||= begin
      @used_token = @google_profile.google_business_connection.refresh_token
      GoogleBusiness::Client.new(@used_token)
    end
  end
end
