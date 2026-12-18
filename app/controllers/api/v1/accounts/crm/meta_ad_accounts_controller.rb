# Meta ad accounts of the ads report: crm/meta_connection/ad_accounts
class Api::V1::Accounts::Crm::MetaAdAccountsController < Api::V1::Accounts::Crm::AdAccountsController
  ERRORS = { token_refused: :token_refused, access_lost: :ads_read_missing, limit: :ads_limit }.freeze

  private

  def connection_class
    CrmMetaConnection
  end

  def render_connection
    render 'api/v1/accounts/crm/meta_connections/show'
  end

  def platform_error_text(error)
    error_text(ERRORS.fetch(error.reason, :meta_unreachable))
  end
end
