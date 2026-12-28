# Meta ad accounts of the ads report: crm/meta_connection/ad_accounts
class Api::V1::Accounts::Crm::MetaAdAccountsController < Api::V1::Accounts::Crm::AdAccountsController
  ERRORS = { token_refused: :token_refused, access_lost: :ads_read_missing, limit: :ads_limit }.freeze
  LOGIN_ERRORS = ERRORS.merge(token_refused: :ads_login_refused, access_lost: :ads_login_permission_missing).freeze

  private

  def connection_class
    CrmMetaConnection
  end

  def render_connection
    render 'api/v1/accounts/crm/meta_connections/show'
  end

  def platform_error_text(error)
    return error_text(ERRORS.fetch(error.reason, :meta_unreachable)) unless @connection.ads_login

    text = error_text(LOGIN_ERRORS.fetch(error.reason, :meta_unreachable))
    @connection.record_ads_refusal(error.message) if error.reason == :token_refused
    text
  end
end
