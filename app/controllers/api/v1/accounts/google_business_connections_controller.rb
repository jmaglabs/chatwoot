# Google Business Profile logins of the account. Administrators only. The token is
# never in an answer.
#
# POST authorization { connection_id:, profile_id: } -> { url: } of the Google page that asks
#      for the permission; Google then goes back to GoogleBusiness::CallbacksController. With
#      connection_id renews that login; without it, enters with one more
# DELETE :id -> forgets a login without profiles. One with profiles goes with the last of them
class Api::V1::Accounts::GoogleBusinessConnectionsController < Api::V1::Accounts::BaseController
  include GoogleBusinessConnectionsConcern

  def index; end

  def destroy
    connection = google_business_connections.find(params[:id])
    return render_google_business_error(I18n.t('google_business.errors.connection_in_use')) unless connection.leave!

    render_google_business
  end

  def authorization
    login = GoogleBusiness::Login.new
    return render_google_business_error(I18n.t('google_business.errors.not_configured')) unless login.configured?

    target = login_target
    nonce = SecureRandom.hex(16)
    cookies.encrypted[GoogleBusiness::Login::COOKIE] = {
      value: nonce, httponly: true, secure: request.ssl?, same_site: :lax, expires: GoogleBusiness::Login::VALID_FOR
    }
    render json: { url: login.url(account: Current.account, user: Current.user, nonce: nonce, **target) }
  end

  private

  def login_target
    return {} if params[:connection_id].blank?

    connection = google_business_connections.find(params[:connection_id])
    profile = connection.profiles.find(params[:profile_id]) if params[:profile_id].present?
    { connection_id: connection.id, profile_id: profile&.id }
  end
end
