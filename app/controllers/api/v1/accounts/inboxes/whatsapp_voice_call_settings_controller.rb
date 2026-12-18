# "Receber ligações" and "Fazer ligações" switches of a WhatsApp Cloud API inbox, and the Calling
# status of the number at Meta (read and changed with the inbox token, never sent to the browser).
# Administrators only.
class Api::V1::Accounts::Inboxes::WhatsappVoiceCallSettingsController < Api::V1::Accounts::BaseController
  requires_account_module :whatsapp_calls
  before_action :fetch_inbox

  def show
    render json: settings_payload
  end

  def update
    @channel.update_receive_voice_calls!(boolean_param(:enabled)) if params.key?(:enabled)
    @channel.update_make_voice_calls!(boolean_param(:outbound_enabled)) if params.key?(:outbound_enabled)
    render json: settings_payload
  end

  # Calling status of the number at Meta (GET /<PHONE_NUMBER_ID>/settings), read with the inbox token.
  def meta_status
    render json: read_meta_status
  end

  # Turns Calling on or off for the number at Meta with the inbox token, then reads the status again.
  def meta_calling
    api_client.update_calling_status(boolean_param(:enabled))
    render json: read_meta_status
  rescue Whatsapp::VoiceCalls::ApiClient::Error => e
    render json: meta_error_payload(e), status: :unprocessable_entity
  end

  private

  def api_client
    @api_client ||= Whatsapp::VoiceCalls::ApiClient.new(@channel)
  end

  def read_meta_status
    return meta_error_payload(Whatsapp::VoiceCalls::ApiClient::Error.new('Missing credentials', code: 'missing_credentials')) unless meta_credentials?

    status = api_client.calling_settings.dig('calling', 'status').to_s.upcase
    { status: status.presence || 'UNKNOWN', error: nil }
  rescue Whatsapp::VoiceCalls::ApiClient::Error => e
    meta_error_payload(e)
  end

  def meta_credentials?
    @channel.provider_config['api_key'].present? && @channel.provider_config['phone_number_id'].present?
  end

  # Meta's message is shown only as a detail; the screen translates known codes (190 = expired token).
  def meta_error_payload(error)
    { status: 'ERROR', error: { code: error.code&.to_s, message: error.message } }
  end

  def boolean_param(key)
    ActiveModel::Type::Boolean.new.cast(params[key]) == true
  end

  def fetch_inbox
    @inbox = Current.account.inboxes.find(params[:inbox_id])
    authorize @inbox, :update?
    @channel = @inbox.channel
    return if @channel.is_a?(Channel::Whatsapp) && @channel.provider == 'whatsapp_cloud'

    render json: { error: 'WhatsApp Cloud API inbox required' }, status: :unprocessable_entity
  end

  def settings_payload
    {
      enabled: @channel.receive_voice_calls?,
      outbound_enabled: @channel.make_voice_calls?,
      embedded_signup: @channel.provider_config['source'] == 'embedded_signup',
      phone_number: @channel.phone_number,
      webhook_url: @channel.webhook_url,
      last_calls_event_at: @channel.last_voice_call_event_at&.iso8601
    }
  end
end
