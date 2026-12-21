# Connection screen of WhatsApp Web inboxes (WAHA, Evolution API, Uazapi, Z-API): status, QR code,
# new QR code and logout. Every provider answers with the same payload, so the screen is shared.
class Api::V1::Accounts::Whatsapp::WahaSessionsController < Api::V1::Accounts::BaseController
  PROVIDER_ERRORS = [Whatsapp::Waha::Client::Error, Whatsapp::Qr::Client::Error].freeze

  before_action :fetch_inbox

  def show
    render json: session_service.state
  rescue *PROVIDER_ERRORS => e
    render_session_error(e)
  end

  def reconnect
    render json: session_service.reconnect!
  rescue *PROVIDER_ERRORS => e
    render_session_error(e)
  end

  def disconnect
    render json: session_service.disconnect!
  rescue *PROVIDER_ERRORS => e
    render_session_error(e)
  end

  private

  def fetch_inbox
    @inbox = Current.account.inboxes.find(params[:inbox_id])
    authorize @inbox, :update?
    raise ActiveRecord::RecordNotFound unless @inbox.channel.is_a?(Channel::Whatsapp) && @inbox.channel.whatsapp_web?
  end

  def channel
    @inbox.channel
  end

  def session_service
    @session_service ||= channel.waha? ? channel.waha_session_service : channel.qr_session_service
  end

  def render_session_error(error)
    Rails.logger.error "[WHATSAPP_WEB] provider=#{channel.provider} account_id=#{Current.account.id} inbox_id=#{@inbox.id} error=#{error.message}"
    render json: { message: error_message(error) }, status: :unprocessable_content
  end

  def error_message(error)
    case error
    when Whatsapp::Waha::Client::NotConfiguredError
      I18n.t('errors.whatsapp.waha.not_configured')
    when Whatsapp::Qr::Client::NotConfiguredError
      I18n.t('errors.whatsapp.qr.not_configured', provider: Whatsapp::Qr::Providers.adapter_class(channel.provider).label)
    else
      error.message
    end
  end
end
