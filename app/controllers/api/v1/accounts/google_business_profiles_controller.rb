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
    return render_message(I18n.t('google_business.errors.profiles_required')) if location_names.nil?

    selection.save(location_names)
    GoogleBusiness::SyncReviewsJob.perform_later(@connection.id)
    GoogleBusinessReview.broadcast(Current.account)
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

  # nil unless it is a list with only names. From the body as it came: Rails takes
  # the nulls out of params, and [null] would turn into the empty list, which
  # leaves every profile.
  def location_names
    @location_names ||= sent_names.then { |names| names if names.is_a?(Array) && names.all? { |name| name.is_a?(String) && name.present? } }
  end

  def sent_names
    body = JSON.parse(request.raw_post)
    body['location_names'] if body.is_a?(Hash)
  rescue JSON::ParserError
    nil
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
