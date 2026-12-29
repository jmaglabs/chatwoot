# The Google Business profiles a login of the account reaches. Administrators only.
#
# GET  .../google_business_connections/:id/available_profiles -> asks Google
# POST .../google_business_connections/:id/available_profiles { location_names: ['locations/1', ...] }
#      -> uses these too; the ones that are there stay
class Api::V1::Accounts::GoogleBusinessAvailableProfilesController < Api::V1::Accounts::BaseController
  include GoogleBusinessConnectionsConcern

  before_action :fetch_connection

  rescue_from GoogleBusiness::Error, with: :render_error

  def index
    render json: { profiles: selection.available }
  end

  def create
    return render_google_business_error(I18n.t('google_business.errors.profiles_required')) if location_names.blank?

    selection.add(location_names)
    GoogleBusiness::SyncReviewsJob.perform_later(@connection.id)
    render_google_business
  end

  private

  def fetch_connection
    @connection = google_business_connections.find(params[:google_business_connection_id])
    raise GoogleBusiness::Error, :token_required unless @connection.token_configured?

    # Not @token: Devise keeps the login of the request there.
    @google_token = @connection.refresh_token
  end

  # nil unless it is a list with only names.
  def location_names
    names = params[:location_names]
    names if names.is_a?(Array) && names.all? { |name| name.is_a?(String) && name.present? }
  end

  def selection
    @selection ||= GoogleBusiness::ProfileSelection.new(@connection)
  end

  def render_error(error)
    @connection.refuse_token!(@google_token, error.message) if error.login?
    render_google_business_error(error.message)
  end
end
