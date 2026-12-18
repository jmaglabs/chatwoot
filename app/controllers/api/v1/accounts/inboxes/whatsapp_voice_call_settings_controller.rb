# "Receber ligações", "Fazer ligações" and recording/transcription choices of a WhatsApp Cloud API inbox, and the Calling
# status of the number at Meta (read and changed with the inbox token, never sent to the browser).
# Administrators only.
class Api::V1::Accounts::Inboxes::WhatsappVoiceCallSettingsController < Api::V1::Accounts::BaseController
  requires_account_module :whatsapp_calls
  before_action :fetch_inbox
  before_action :check_outbound_requirements, only: :update
  before_action :check_capture_requirements, only: :update
  before_action :check_sip_conflict, only: [:update, :meta_calling]

  # Meta: no app subscribed to the `calls` webhook field yet.
  CALLS_FIELD_MISSING = '138018'.freeze

  def show
    render json: settings_payload
  end

  def update
    @channel.update_receive_voice_calls!(boolean_param(:enabled)) if params.key?(:enabled)
    @channel.update_make_voice_calls!(boolean_param(:outbound_enabled)) if params.key?(:outbound_enabled)
    @channel.update_voice_call_capture!(**capture_params) if params.key?(:capture)
    render json: settings_payload
  end

  # Calling status of the number at Meta (GET /<PHONE_NUMBER_ID>/settings), read with the inbox token.
  def meta_status
    render json: read_meta_status
  end

  # Frees the number from the other calling system (SIP). Only right when Meta, read again, shows SIP off.
  def meta_sip_off
    api_client.disable_sip
    Rails.logger.info("[WHATSAPP_VOICE_CALL] SIP turned off channel_id=#{@channel.id} user_id=#{Current.user.id}")
    meta = read_meta_status
    return render json: meta if meta[:sip] && !meta[:sip][:enabled]

    code = meta[:sip] ? 'sip_still_active' : 'sip_unconfirmed'
    render json: meta.merge(error: { code: code, message: nil }), status: :unprocessable_entity
  rescue Whatsapp::VoiceCalls::ApiClient::Error => e
    render json: meta_error_payload(e), status: :unprocessable_entity
  end

  # Turns Calling on or off for the number at Meta with the inbox token, then reads the status again.
  def meta_calling
    enabled = boolean_param(:enabled)
    change_calling_status(enabled)
    meta = read_meta_status
    # Meta accepted the change but did not send the status back.
    meta[:status] = enabled ? 'ENABLED' : 'DISABLED' if meta[:status] == 'UNKNOWN'
    render json: meta
  rescue Whatsapp::VoiceCalls::ApiClient::Error => e
    render json: meta_error_payload(e), status: :unprocessable_entity
  end

  private

  def change_calling_status(enabled)
    api_client.update_calling_status(enabled)
  rescue Whatsapp::VoiceCalls::ApiClient::Error => e
    raise unless enabled && e.code.to_s == CALLS_FIELD_MISSING && @channel.subscribe_voice_call_webhook

    api_client.update_calling_status(enabled)
  end

  # "Fazer ligações" needs "Receber ligações" and the account resource; the screen locks the step the same way.
  def check_outbound_requirements
    return unless boolean_param(:outbound_enabled)

    receive_on = params.key?(:enabled) ? boolean_param(:enabled) : @channel.receive_voice_calls?
    return render_settings_error('receive_calls_off') unless receive_on
    return if AccountModules.enabled?(Current.account, 'whatsapp_outbound_calls')

    render_settings_error('resource_off')
  end

  # Meta refuses the call when the purpose or the language of the announcement is wrong, so they are checked here first.
  def check_capture_requirements
    return unless params.key?(:capture)

    error = @channel.voice_call_capture_error(**capture_params)
    render_settings_error(error) if error
  end

  def capture_params
    capture = params.require(:capture).permit(:record, :transcribe, :purpose, :language)
    cast = ActiveModel::Type::Boolean.new
    { record: cast.cast(capture[:record]) == true, transcribe: cast.cast(capture[:transcribe]) == true,
      purpose: capture[:purpose].to_s.squish, language: capture[:language].to_s }
  end

  # With SIP on, the number only works in the other calling system, so nothing is turned on here.
  def check_sip_conflict
    return unless boolean_param(:enabled) || boolean_param(:outbound_enabled)

    render_settings_error('sip_active') if Whatsapp::VoiceCalls::SipStatus.active_at_meta?(@channel)
  end

  def render_settings_error(code)
    render json: { error: code }, status: :unprocessable_entity
  end

  def api_client
    @api_client ||= Whatsapp::VoiceCalls::ApiClient.new(@channel)
  end

  def read_meta_status
    return meta_error_payload(Whatsapp::VoiceCalls::ApiClient::Error.new('Missing credentials', code: 'missing_credentials')) unless meta_credentials?

    settings = api_client.calling_settings
    status = settings.dig('calling', 'status').to_s.upcase
    { status: status.presence || 'UNKNOWN', error: nil, sip: Whatsapp::VoiceCalls::SipStatus.new(settings).payload }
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
      capture: @channel.voice_call_capture_settings,
      capture_languages: WhatsappVoiceCallCaptureSettings::LANGUAGES,
      embedded_signup: @channel.provider_config['source'] == 'embedded_signup',
      phone_number: @channel.phone_number,
      webhook_url: @channel.webhook_url,
      last_calls_event_at: @channel.last_voice_call_event_at&.iso8601
    }
  end
end
