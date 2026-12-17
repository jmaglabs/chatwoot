# Thin client for the Meta Flows API. The inbox access token stays on the server.
#
#   GET /<WABA_ID>/flows                                  list (cursor paging)
#   GET /<FLOW_ID>?fields=preview.invalidate(false)       preview link (valid for 30 days)
#   GET /<FLOW_ID>/assets                                 Flow JSON download link
class Whatsapp::Flows::ApiClient
  class Error < StandardError
    attr_reader :code

    def initialize(message, code: nil)
      super(message)
      @code = code
    end
  end

  LIST_FIELDS = 'id,name,status,categories,validation_errors,json_version'.freeze
  PAGE_LIMIT = 100
  MAX_PAGES = 10
  MAX_FLOW_JSON_BYTES = 1.megabyte
  TIMEOUT = 15

  def initialize(channel)
    @channel = channel
  end

  def list_flows
    flows = []
    after = nil
    MAX_PAGES.times do
      body = get_json("#{waba_id}/flows", fields: LIST_FIELDS, limit: PAGE_LIMIT, after: after)
      flows.concat(Array(body['data']))
      after = body.dig('paging', 'cursors', 'after')
      break if after.blank? || body.dig('paging', 'next').blank?
    end
    flows
  end

  # { 'preview_url' => ..., 'expires_at' => ... } or nil
  def preview(flow_id)
    get_json(flow_id.to_s, fields: 'preview.invalidate(false)')['preview']
  end

  # Parsed Flow JSON, or nil when Meta does not return it.
  def flow_json(flow_id)
    asset = Array(get_json("#{flow_id}/assets")['data']).find { |item| item['asset_type'] == 'FLOW_JSON' }
    return if asset.blank? || asset['download_url'].blank?

    response = HTTParty.get(asset['download_url'], timeout: TIMEOUT)
    return unless response.success? && response.body.to_s.bytesize <= MAX_FLOW_JSON_BYTES

    JSON.parse(response.body)
  rescue JSON::ParserError
    nil
  end

  private

  def get_json(path, query = {})
    response = HTTParty.get("#{base_url}/#{path}", headers: headers, query: query.compact, timeout: TIMEOUT)
    return response.parsed_response if response.success? && response.parsed_response.is_a?(Hash)

    raise_error(path, response)
  rescue Net::OpenTimeout, Net::ReadTimeout, SocketError, Errno::ECONNREFUSED => e
    raise Error, e.message
  end

  def raise_error(path, response)
    error = response.parsed_response.is_a?(Hash) ? (response.parsed_response['error'] || {}) : {}
    message = error['error_user_msg'].presence || error['message'].presence || "HTTP #{response.code}"
    Rails.logger.warn("[WHATSAPP_FLOWS] GET #{path.split('/').last} failed channel_id=#{@channel.id} http=#{response.code} code=#{error['code']}")
    raise Error.new(message, code: error['code'])
  end

  def waba_id
    id = @channel.provider_config['business_account_id']
    raise Error, I18n.t('whatsapp_flows.errors.waba_missing') if id.blank?

    id
  end

  def base_url
    "#{ENV.fetch('WHATSAPP_CLOUD_BASE_URL', 'https://graph.facebook.com')}/#{GlobalConfigService.load('WHATSAPP_API_VERSION', 'v22.0')}"
  end

  def headers
    { 'Authorization' => "Bearer #{@channel.provider_config['api_key']}" }
  end
end
