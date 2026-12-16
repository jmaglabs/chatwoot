# Thin client for the Meta Calling API: POST /<PHONE_NUMBER_ID>/calls.
# The inbox access token stays on the server; agents only talk to Chatwoot.
class Whatsapp::VoiceCalls::ApiClient
  class Error < StandardError
    attr_reader :code

    def initialize(message, code: nil)
      super(message)
      @code = code
    end
  end

  DEFAULT_API_VERSION = 'v23.0'.freeze

  def initialize(channel)
    @channel = channel
  end

  def pre_accept(call_id, sdp_answer)
    post_action(call_id, 'pre_accept', session: { sdp_type: 'answer', sdp: sdp_answer })
  end

  def accept(call_id, sdp_answer, callback_data: nil)
    post_action(call_id, 'accept', session: { sdp_type: 'answer', sdp: sdp_answer }, biz_opaque_callback_data: callback_data)
  end

  def reject(call_id)
    post_action(call_id, 'reject')
  end

  def terminate(call_id)
    post_action(call_id, 'terminate')
  end

  private

  def post_action(call_id, action, extra = {})
    body = { messaging_product: 'whatsapp', call_id: call_id, action: action }.merge(extra.compact)
    response = HTTParty.post(calls_url, headers: headers, body: body.to_json, timeout: 15)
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
    base = ENV.fetch('WHATSAPP_CLOUD_BASE_URL', 'https://graph.facebook.com')
    version = ENV.fetch('WHATSAPP_CALLING_API_VERSION', DEFAULT_API_VERSION)
    "#{base}/#{version}/#{@channel.provider_config['phone_number_id']}/calls"
  end

  def headers
    { 'Authorization' => "Bearer #{@channel.provider_config['api_key']}", 'Content-Type' => 'application/json' }
  end
end
