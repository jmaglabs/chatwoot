# Google Ads login of the account, for the ads report. Administrators only. The
# token is never in an answer.
#
# POST authorization -> { url: } of the Google page that asks for the permission;
#      Google then goes back to GoogleAds::CallbacksController
# DELETE -> forgets the login; the spend already read stays
class Api::V1::Accounts::Crm::GoogleConnectionsController < Api::V1::Accounts::BaseController
  requires_account_module :crm_ads

  before_action :fetch_connection

  def show; end

  def destroy
    @connection.disconnect! if @connection.persisted?
    render :show
  end

  def authorization
    login = Crm::AdSpend::GoogleLogin.new
    return render_not_configured unless login.configured?

    nonce = SecureRandom.hex(16)
    cookies.encrypted[Crm::AdSpend::GoogleLogin::COOKIE] = {
      value: nonce, httponly: true, secure: request.ssl?, same_site: :lax, expires: Crm::AdSpend::GoogleLogin::VALID_FOR
    }
    render json: { url: login.url(account: Current.account, user: Current.user, nonce: nonce) }
  end

  private

  def fetch_connection
    @connection = CrmGoogleConnection.for(Current.account)
    authorize @connection
  end

  def render_not_configured
    render json: { message: CrmGoogleConnection.error_text(:not_configured) }, status: :unprocessable_entity
  end
end
