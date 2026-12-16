# Connection screen of WAHA inboxes: status, QR code, new QR code and logout.
class Api::V1::Accounts::Whatsapp::WahaSessionsController < Api::V1::Accounts::BaseController
  before_action :fetch_inbox

  def show
    render json: session_service.state
  rescue Whatsapp::Waha::Client::Error => e
    render_waha_error(e)
  end

  def reconnect
    render json: session_service.reconnect!
  rescue Whatsapp::Waha::Client::Error => e
    render_waha_error(e)
  end

  def disconnect
    render json: session_service.disconnect!
  rescue Whatsapp::Waha::Client::Error => e
    render_waha_error(e)
  end

  private

  def fetch_inbox
    @inbox = Current.account.inboxes.find(params[:inbox_id])
    authorize @inbox, :update?
    raise ActiveRecord::RecordNotFound unless @inbox.channel.is_a?(Channel::Whatsapp) && @inbox.channel.waha?
  end

  def session_service
    @session_service ||= @inbox.channel.waha_session_service
  end

  def render_waha_error(error)
    Rails.logger.error "[WAHA] account_id=#{Current.account.id} inbox_id=#{@inbox.id} error=#{error.message}"
    message = error.is_a?(Whatsapp::Waha::Client::NotConfiguredError) ? I18n.t('errors.whatsapp.waha.not_configured') : error.message
    render json: { message: message }, status: :unprocessable_content
  end
end
