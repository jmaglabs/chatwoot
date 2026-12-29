# Google Business Profile login of the account. Administrators only. The token is
# never in an answer.
#
# POST authorization -> { url: } of the Google page that asks for the permission;
#      Google then goes back to GoogleBusiness::CallbacksController
# DELETE -> forgets the login and frees its profiles for another account
class Api::V1::Accounts::GoogleBusinessConnectionsController < Api::V1::Accounts::BaseController
  before_action :fetch_connection

  def show; end

  def destroy
    @connection.disconnect! if @connection.persisted?
    GoogleBusinessReview.broadcast(Current.account)
    render :show
  end

  def authorization
    login = GoogleBusiness::Login.new
    return render_not_configured unless login.configured?

    nonce = SecureRandom.hex(16)
    cookies.encrypted[GoogleBusiness::Login::COOKIE] = {
      value: nonce, httponly: true, secure: request.ssl?, same_site: :lax, expires: GoogleBusiness::Login::VALID_FOR
    }
    render json: { url: login.url(account: Current.account, user: Current.user, nonce: nonce) }
  end

  private

  def fetch_connection
    @connection = GoogleBusinessConnection.for(Current.account)
    authorize @connection
  end

  def render_not_configured
    render json: { message: I18n.t('google_business.errors.not_configured') }, status: :unprocessable_entity
  end
end
