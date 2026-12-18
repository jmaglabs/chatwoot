# Google ad accounts of the ads report: crm/google_connection/ad_accounts
class Api::V1::Accounts::Crm::GoogleAdAccountsController < Api::V1::Accounts::Crm::AdAccountsController
  ERRORS = { token_refused: :token_refused, access_lost: :access_lost, limit: :limit }.freeze

  private

  def connection_class
    CrmGoogleConnection
  end

  def render_connection
    render 'api/v1/accounts/crm/google_connections/show'
  end

  def platform_error_text(error)
    @connection.record_token_check(status: 'invalid', error: error.message) if error.reason == :token_refused
    # What the Google Cloud project still needs: the message already is ours.
    return error.message if error.reason == :not_ready

    error_text(ERRORS.fetch(error.reason, :unreachable))
  end
end
