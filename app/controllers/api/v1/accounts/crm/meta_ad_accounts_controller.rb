# Meta ad accounts of the ads report. Administrators only.
#
# GET   crm/meta_connection/ad_accounts -> asks Meta which ones the token reads
# PATCH crm/meta_connection/ad_accounts { ids: ['123', ...] } -> the ones to use
#       (an empty list turns the reading off)
class Api::V1::Accounts::Crm::MetaAdAccountsController < Api::V1::Accounts::BaseController
  requires_account_module :crm_ads

  ERRORS = { token_refused: :token_refused, access_lost: :ads_read_missing, limit: :ads_limit }.freeze

  before_action :fetch_connection

  rescue_from Crm::AdSpend::Error, with: :render_meta_error

  def show
    return render_token_required unless @connection.token_configured?

    render json: { ad_accounts: selection.available }
  end

  def update
    return render_message(CrmMetaConnection.error_text(:ad_accounts_required)) unless params[:ids].is_a?(Array)

    ids = Array(params.permit(ids: [])[:ids]).compact_blank
    return render_token_required if ids.any? && !@connection.token_configured?

    unknown = selection.save(ids)
    return render_message(CrmMetaConnection.error_text(:ad_account_unknown, ids: unknown.join(', '))) if unknown.any?

    render 'api/v1/accounts/crm/meta_connections/show'
  end

  private

  def fetch_connection
    @connection = CrmMetaConnection.for(Current.account)
    authorize @connection, :update?
  end

  def selection
    @selection ||= Crm::AdSpend::AccountSelection.new(@connection)
  end

  def render_meta_error(error)
    render_message(CrmMetaConnection.error_text(ERRORS.fetch(error.reason, :meta_unreachable)))
  end

  def render_token_required
    render_message(CrmMetaConnection.error_text(:token_required))
  end

  def render_message(message)
    render json: { message: message }, status: :unprocessable_entity
  end
end
