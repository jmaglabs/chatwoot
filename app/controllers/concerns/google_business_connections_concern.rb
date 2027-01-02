# The Google Business logins of the account with their profiles, which every action of this
# screen answers with. Administrators only.
module GoogleBusinessConnectionsConcern
  extend ActiveSupport::Concern

  included do
    account_system :social
    before_action :authorize_google_business
    helper_method :google_business_connections
  end

  private

  def authorize_google_business
    authorize GoogleBusinessConnection, :manage?
  end

  def google_business_connections
    GoogleBusinessConnection.where(account_id: Current.account.id).includes(:connected_by, :profiles).order(:id)
  end

  def google_business_profiles
    GoogleBusinessProfile.where(account_id: Current.account.id)
  end

  # After a change: the open screens show it too.
  def render_google_business
    GoogleBusinessReview.broadcast(Current.account)
    render 'api/v1/accounts/google_business_connections/index'
  end

  def render_google_business_error(message)
    render json: { message: message }, status: :unprocessable_entity
  end
end
