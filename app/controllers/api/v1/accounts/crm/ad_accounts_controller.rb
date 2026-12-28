# Ad accounts of the ads report, one subclass per platform. Administrators only.
#
# GET   .../ad_accounts -> asks the platform which ones the token reads
# PATCH .../ad_accounts { ids: ['123', ...] } -> the ones to use
#       (an empty list turns the reading off)
class Api::V1::Accounts::Crm::AdAccountsController < Api::V1::Accounts::BaseController
  requires_account_module :crm_ads

  before_action :fetch_connection

  rescue_from Crm::AdSpend::Error, with: :render_platform_error

  def show
    return render_token_required if @connection.ads_credential.blank?

    render json: { ad_accounts: selection.available }
  end

  def update
    return render_message(error_text(:ad_accounts_required)) unless params[:ids].is_a?(Array)

    ids = Array(params.permit(ids: [])[:ids]).compact_blank
    return render_token_required if ids.any? && @connection.ads_credential.blank?

    unknown = selection.save(ids)
    return render_message(error_text(:ad_account_unknown, ids: unknown.join(', '))) if unknown.any?

    render_connection
  end

  private

  # Model with the token of the account for this platform.
  def connection_class
    raise NotImplementedError
  end

  def render_connection
    raise NotImplementedError
  end

  # Text for a Crm::AdSpend::Error.
  def platform_error_text(error)
    raise NotImplementedError
  end

  def fetch_connection
    @connection = connection_class.for(Current.account)
    authorize @connection, :update?
  end

  def selection
    @selection ||= Crm::AdSpend::AccountSelection.new(@connection)
  end

  def error_text(...)
    connection_class.error_text(...)
  end

  def render_platform_error(error)
    render_message(platform_error_text(error))
  end

  def render_token_required
    render_message(error_text(:token_required))
  end

  def render_message(message)
    render json: { message: message }, status: :unprocessable_entity
  end
end
