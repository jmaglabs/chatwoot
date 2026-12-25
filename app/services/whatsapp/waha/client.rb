# Thin HTTP client for the WAHA REST API (https://waha.devlike.pro/swagger/openapi.json).
# The base URL and the X-Api-Key come from Whatsapp::Waha::Config unless given explicitly
# (the Super Admin connection test passes the values being edited).
class Whatsapp::Waha::Client
  class Error < StandardError
    attr_reader :status

    def initialize(message, status: nil)
      @status = status
      super(message)
    end

    def not_found?
      status == 404
    end
  end

  class NotConfiguredError < Error; end

  OPEN_TIMEOUT = 5
  READ_TIMEOUT = 30
  SEND_TIMEOUT = 90
  TYPING_TIMEOUT = 5
  REACTION_TIMEOUT = 15

  attr_reader :base_url

  def initialize(base_url: Whatsapp::Waha::Config.api_url, api_key: Whatsapp::Waha::Config.api_key)
    @base_url = base_url.to_s.strip.delete_suffix('/')
    @api_key = api_key.to_s.strip
    raise NotConfiguredError, 'WAHA is not configured' if @base_url.blank? || @api_key.blank?
  end

  def server_version
    get('/api/server/version')
  end

  def session(name)
    get("/api/sessions/#{escape(name)}")
  end

  def create_session(name, config)
    post('/api/sessions', { name: name, start: true, config: config })
  end

  def update_session(name, config)
    request(:put, "/api/sessions/#{escape(name)}", body: { config: config })
  end

  def delete_session(name)
    request(:delete, "/api/sessions/#{escape(name)}")
  end

  def start_session(name)
    post("/api/sessions/#{escape(name)}/start")
  end

  def restart_session(name)
    post("/api/sessions/#{escape(name)}/restart")
  end

  def logout_session(name)
    post("/api/sessions/#{escape(name)}/logout", {})
  end

  def me(name)
    get("/api/sessions/#{escape(name)}/me")
  end

  # Base64 PNG of the current QR code: { 'mimetype' => 'image/png', 'data' => '...' }
  def qr_image(name)
    get("/api/#{escape(name)}/auth/qr", query: { format: 'image' })
  end

  # { 'lid' => '123@lid', 'pn' => '5511999999999@c.us' }; pn is blank while WAHA does not know it.
  def phone_number_for_lid(name, lid)
    get("/api/#{escape(name)}/lids/#{escape(lid)}")
  end

  # Group info (GET /api/{session}/groups/{id}); the fields depend on the engine.
  def group(name, group_id)
    get("/api/#{escape(name)}/groups/#{escape(group_id)}")
  end

  # kind: :text, :image, :file, :voice, :video, :location or :contact_vcard (POST /api/sendText, /api/sendImage...)
  def send_message(kind, payload)
    post("/api/send#{kind.to_s.camelize}", payload, timeout: SEND_TIMEOUT)
  end

  # "typing…" in the customer's chat (POST /api/startTyping and /api/stopTyping).
  def start_typing(session, chat_id)
    post('/api/startTyping', { session: session, chatId: chat_id }, timeout: TYPING_TIMEOUT)
  end

  def stop_typing(session, chat_id)
    post('/api/stopTyping', { session: session, chatId: chat_id }, timeout: TYPING_TIMEOUT)
  end

  # An empty reaction removes it (PUT /api/reaction).
  def react(session, message_id, reaction)
    request(:put, '/api/reaction', body: { session: session, messageId: message_id, reaction: reaction }, timeout: REACTION_TIMEOUT)
  end

  # Media links that WAHA puts in webhooks may carry its internal host name. Only the
  # /api/files/... path is kept and joined to the configured URL, so downloads never leave
  # the WAHA server and the API key is never sent elsewhere.
  def file_url(media_url)
    path = URI.parse(media_url.to_s).path.to_s
    return if path.blank? || !path.start_with?('/api/files/') || path.include?('..')

    "#{base_url}#{path}"
  rescue URI::InvalidURIError
    nil
  end

  def download(media_url, max_size:)
    url = file_url(media_url)
    raise Error, 'Media URL outside the WAHA files API' if url.blank?

    # No redirects: the API key must never follow the request to another address.
    Down.download(url, headers: auth_headers, max_size: max_size, max_redirects: 0,
                       open_timeout: OPEN_TIMEOUT, read_timeout: SEND_TIMEOUT)
  end

  private

  def get(path, query: nil)
    request(:get, path, query: query)
  end

  def post(path, body = nil, timeout: READ_TIMEOUT)
    request(:post, path, body: body, timeout: timeout)
  end

  def request(method, path, body: nil, query: nil, timeout: READ_TIMEOUT)
    options = { headers: request_headers, open_timeout: OPEN_TIMEOUT, read_timeout: timeout, follow_redirects: false }
    options[:body] = body.to_json unless body.nil?
    options[:query] = query if query.present?
    response = HTTParty.public_send(method, "#{base_url}#{path}", options)
    raise Error.new(error_message(response), status: response.code) unless response.success?

    response.parsed_response
  rescue HTTParty::Error, SocketError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError, JSON::ParserError => e
    raise Error, "WAHA request failed: #{e.class.name}"
  end

  def request_headers
    auth_headers.merge('Content-Type' => 'application/json', 'Accept' => 'application/json')
  end

  def auth_headers
    { 'X-Api-Key' => @api_key }
  end

  def error_message(response)
    parsed = response.parsed_response
    detail = parsed.is_a?(Hash) ? (parsed['message'] || parsed['error']) : nil
    detail = detail.join(', ') if detail.is_a?(Array)
    ["WAHA returned HTTP #{response.code}", detail.to_s.truncate(200).presence].compact.join(': ')
  rescue StandardError
    "WAHA returned HTTP #{response.code}"
  end

  def escape(value)
    ERB::Util.url_encode(value.to_s)
  end
end
