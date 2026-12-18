# Thin client for the Meta Calling API: POST /<PHONE_NUMBER_ID>/calls,
# GET /<PHONE_NUMBER_ID>/call_permissions and GET/POST /<PHONE_NUMBER_ID>/settings. The inbox access token stays on the server;
# agents only talk to Chatwoot.
class Whatsapp::VoiceCalls::ApiClient
  class Error < StandardError
    attr_reader :code

    def initialize(message, code: nil)
      super(message)
      @code = code
    end
  end

  DEFAULT_API_VERSION = 'v23.0'.freeze
  # SystemCallError covers every Errno (refused, reset, unreachable, timed out); IOError covers EOFError.
  NETWORK_ERRORS = [Timeout::Error, SocketError, SystemCallError, IOError, OpenSSL::SSL::SSLError, Net::ProtocolError].freeze

  def initialize(channel)
    @channel = channel
  end

  def pre_accept(call_id, sdp_answer)
    post_action(call_id, 'pre_accept', session: { sdp_type: 'answer', sdp: sdp_answer })
  end

  def accept(call_id, sdp_answer, callback_data: nil)
    post_action(call_id, 'accept', session: { sdp_type: 'answer', sdp: sdp_answer }, biz_opaque_callback_data: callback_data,
                                   **@channel.voice_call_capture_params)
  end

  def reject(call_id)
    post_action(call_id, 'reject')
  end

  def terminate(call_id)
    post_action(call_id, 'terminate')
  end

  # Business-initiated call. `identifier` is the contact's WhatsApp number (digits) or BSUID.
  # Returns Meta's call id (wacid...). Meta's SDP answer arrives later in the `connect` webhook.
  def connect(identifier, sdp_offer, callback_data:)
    body = { messaging_product: 'whatsapp', **recipient_params(identifier), action: 'connect',
             session: { sdp_type: 'offer', sdp: sdp_offer }, biz_opaque_callback_data: callback_data, **messaging_account_params,
             **@channel.voice_call_capture_params }
    response = with_network_errors { HTTParty.post(calls_url, headers: headers, body: body.to_json, timeout: 15) }
    call_id = response.parsed_response.dig('calls', 0, 'id') if response.success? && response.parsed_response.is_a?(Hash)
    return call_id if call_id.present?

    raise_error('connect', response)
  end

  # Call permission of one contact: { 'permission' => { 'status' => ... }, 'actions' => [...] }.
  def call_permissions(identifier)
    key = identifier.to_s.match?(RegexHelper::WHATSAPP_BSUID_REGEX) ? :recipient : :user_wa_id
    response = with_network_errors { HTTParty.get("#{base_url}/call_permissions", headers: headers, query: { key => identifier }, timeout: 10) }
    return response.parsed_response if response.success? && response.parsed_response.is_a?(Hash)

    raise_error('call_permissions', response)
  end

  # Calling settings of the number: GET /<PHONE_NUMBER_ID>/settings -> { 'calling' => { 'status' => 'ENABLED' } }.
  def calling_settings
    response = with_network_errors { HTTParty.get(settings_url, headers: headers, timeout: 10) }
    return response.parsed_response if response.success? && response.parsed_response.is_a?(Hash)

    raise_error('settings', response)
  end

  # Turns Calling on or off for the number: POST /<PHONE_NUMBER_ID>/settings {"calling":{"status":"ENABLED"}}.
  def update_calling_status(enabled)
    update_settings(calling: { status: enabled ? 'ENABLED' : 'DISABLED' })
  end

  # Frees the number from another calling system that uses SIP. Meta keeps the stored servers, so SIP can be turned on again.
  def disable_sip
    update_settings(calling: { sip: { status: 'DISABLED' } })
  end

  # Recording or transcript of a call, as a Tempfile. The link in the webhook lives 5 minutes, so a new one is always
  # asked with the media id (GET /<MEDIA_ID>). The link only opens with the inbox token and never leaves the server.
  def download_media(media_id, max_size:)
    response = with_network_errors { HTTParty.get("#{api_root}/#{media_id}", headers: headers, timeout: 10) }
    url = response.parsed_response['url'] if response.success? && response.parsed_response.is_a?(Hash)
    raise_error('media', response) if url.blank?

    Down.download(url, headers: headers.slice('Authorization'), max_size: max_size, open_timeout: 10, read_timeout: 60)
  rescue Down::Error => e
    raise Error.new("media download failed (#{e.class})", code: 'download')
  end

  private

  def update_settings(body)
    response = with_network_errors { HTTParty.post(settings_url, headers: headers, body: body.to_json, timeout: 15) }
    return true if response.success? && response.parsed_response.is_a?(Hash) && response.parsed_response['success']

    raise_error('update_settings', response)
  end

  def with_network_errors
    yield
  rescue *NETWORK_ERRORS => e
    Rails.logger.warn("[WHATSAPP_VOICE_CALL] Meta unreachable channel_id=#{@channel.id}: #{e.class}")
    raise Error.new('Meta unreachable', code: 'network')
  end

  def settings_url
    "#{base_url}/settings"
  end

  def recipient_params(identifier)
    identifier.to_s.match?(RegexHelper::WHATSAPP_BSUID_REGEX) ? { recipient: identifier } : { to: identifier }
  end

  def messaging_account_params
    messaging_account_id = @channel.provider_config['messaging_account_id']
    messaging_account_id.present? ? { messaging_account_id: messaging_account_id } : {}
  end

  def post_action(call_id, action, extra = {})
    body = { messaging_product: 'whatsapp', call_id: call_id, action: action }.merge(extra.compact)
    response = with_network_errors { HTTParty.post(calls_url, headers: headers, body: body.to_json, timeout: 15) }
    return true if response.success? && response.parsed_response.is_a?(Hash) && response.parsed_response['success']

    raise_error(action, response)
  end

  def raise_error(action, response)
    error = response.parsed_response.is_a?(Hash) ? (response.parsed_response['error'] || {}) : {}
    message = error['error_user_msg'].presence || error['message'].presence || "HTTP #{response.code}"
    Rails.logger.warn("[WHATSAPP_VOICE_CALL] #{action} failed channel_id=#{@channel.id} http=#{response.code} code=#{error['code']} #{message}")
    raise Error.new(message, code: error['code'])
  end

  def calls_url
    "#{base_url}/calls"
  end

  def base_url
    "#{api_root}/#{@channel.provider_config['phone_number_id']}"
  end

  def api_root
    base = ENV.fetch('WHATSAPP_CLOUD_BASE_URL', 'https://graph.facebook.com')
    "#{base}/#{ENV.fetch('WHATSAPP_CALLING_API_VERSION', DEFAULT_API_VERSION)}"
  end

  def headers
    { 'Authorization' => "Bearer #{@channel.provider_config['api_key']}", 'Content-Type' => 'application/json' }
  end
end
