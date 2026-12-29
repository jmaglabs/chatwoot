# Google Business profiles of the account. Administrators only.
#
# GET   .../google_business_connection/profiles -> asks Google which ones the login reaches
# PATCH .../google_business_connection/profiles { location_names: ['locations/1', ...] }
#       -> the ones to use (an empty list leaves all of them)
class Api::V1::Accounts::GoogleBusinessProfilesController < Api::V1::Accounts::BaseController
  before_action :fetch_connection

  rescue_from GoogleBusiness::Error, with: :render_error

  def show
    render json: { profiles: selection.available }
  end

  def update
    return render_message(I18n.t('google_business.errors.profiles_required')) unless params[:location_names].is_a?(Array)

    selection.save(Array(params.permit(location_names: [])[:location_names]).compact_blank)
    render 'api/v1/accounts/google_business_connections/show'
  end

  private

  def fetch_connection
    @connection = GoogleBusinessConnection.for(Current.account)
    authorize @connection, :update?
    raise GoogleBusiness::Error, :token_required unless @connection.token_configured?

    # Not @token: Devise keeps the login of the request there.
    @google_token = @connection.refresh_token
  end

  def selection
    @selection ||= GoogleBusiness::ProfileSelection.new(@connection)
  end

  def render_error(error)
    @connection.refuse_token!(@google_token, error.message) if error.login?
    render_message(error.message)
  end

  def render_message(message)
    render json: { message: message }, status: :unprocessable_entity
  end
end
