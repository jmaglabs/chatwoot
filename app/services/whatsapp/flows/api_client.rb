# Thin client for the Meta Flows API. The inbox access token stays on the server.
#
#   GET /<WABA_ID>/flows                                  list (cursor paging)
#   GET /<FLOW_ID>?fields=preview.invalidate(false)       preview link (valid for 30 days)
#   GET /<FLOW_ID>/assets                                 Flow JSON download link
#   GET /<FLOW_ID>?fields=...                             one Flow
#   POST /<WABA_ID>/flows                                 create (or clone with clone_flow_id)
#   POST /<FLOW_ID>/assets                                upload the Flow JSON (multipart, DRAFT only)
#   POST /<FLOW_ID>/publish | /deprecate                  irreversible on Meta
#   DELETE /<FLOW_ID>                                     DRAFT only
class Whatsapp::Flows::ApiClient
  # The message is the text for the screen (never the raw Meta text);
  # kind is :token when Meta refused the inbox access token.
  class Error < StandardError
    attr_reader :code, :kind

    def initialize(message, code: nil, kind: nil)
      super(message)
      @code = code
      @kind = kind
    end

    def token_invalid?
      kind == :token
    end
  end

  LIST_FIELDS = 'id,name,status,categories,validation_errors,json_version'.freeze
  PAGE_LIMIT = 100
  MAX_PAGES = 10
  MAX_FLOW_JSON_BYTES = 1.megabyte
  TIMEOUT = 15
  NETWORK_ERRORS = [Net::OpenTimeout, Net::ReadTimeout, SocketError, Errno::ECONNREFUSED, Errno::ECONNRESET].freeze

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

  def flow(flow_id)
    get_json(flow_id.to_s, fields: LIST_FIELDS)
  end

  # { 'id' => ..., 'success' => true, 'validation_errors' => [...] }
  def create_flow(name:, categories:, clone_flow_id: nil)
    request(:post, "#{waba_id}/flows", body: { name: name, categories: categories, clone_flow_id: clone_flow_id }.compact.to_json,
                                       headers: { 'Content-Type' => 'application/json' })
  end

  # { 'success' => true, 'validation_errors' => [...] }. The JSON goes as the
  # file "flow.json", the way Meta expects it.
  def upload_flow_json(flow_id, json_text)
    Dir.mktmpdir('whatsapp-flow') do |dir|
      path = File.join(dir, 'flow.json')
      File.write(path, json_text)
      File.open(path) do |file|
        request(:post, "#{flow_id}/assets", body: { file: file, name: 'flow.json', asset_type: 'FLOW_JSON' }, multipart: true)
      end
    end
  end

  def publish(flow_id)
    request(:post, "#{flow_id}/publish")
  end

  def deprecate(flow_id)
    request(:post, "#{flow_id}/deprecate")
  end

  def delete_flow(flow_id)
    request(:delete, flow_id.to_s)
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
  rescue JSON::ParserError, *NETWORK_ERRORS
    nil
  end

  private

  def get_json(path, query = {})
    request(:get, path, query: query.compact)
  end

  def request(method, path, **options)
    extra_headers = options.delete(:headers) || {}
    response = HTTParty.send(method, "#{base_url}/#{path}", **options, headers: headers.merge(extra_headers), timeout: TIMEOUT)
    error = Whatsapp::MetaError.track(@channel, response)
    return response.parsed_response if error.nil? && response.parsed_response.is_a?(Hash)

    raise_error(method, path, response, error || Whatsapp::MetaError.new(nil))
  rescue *NETWORK_ERRORS => e
    Rails.logger.warn("[WHATSAPP_FLOWS] #{method.upcase} #{path.split('/').last} failed channel_id=#{@channel.id}: #{e.class}")
    raise Error, I18n.t('whatsapp_meta_errors.network')
  end

  def raise_error(method, path, response, error)
    Rails.logger.warn(
      "[WHATSAPP_FLOWS] #{method.upcase} #{path.split('/').last} failed channel_id=#{@channel.id} http=#{response.code} #{error.log_details}"
    )
    raise Error.new(error.user_message(@channel), code: error.code, kind: error.kind)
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
