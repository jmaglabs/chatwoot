# A client of a remote MCP server (CrmAiTool of kind "mcp"), in the Streamable HTTP
# transport with JSON-RPC 2.0: it lists the tools of the server and calls one.
#
#   client = Crm::AiTools::McpClient.new(tool)
#   client.list_tools # => [{ 'name' => ..., 'description' => ..., 'inputSchema' => {...}, 'annotations' => {...} }]
#   client.call_tool('get_order', { 'id' => '42' }) # => { 'content' => [...], 'isError' => false }
#
# Every use starts with the initialize handshake (revisions up to 2025-11-25) and its own
# session, and ends it with DELETE when the server named one (Mcp-Session-Id), so that
# the server can let it go. A server without that support answers 405: nothing to do.
# Closing never fails the use, and waits at most CLOSE_TIMEOUT.
# A server that only speaks the stateless revision 2026-07-28 refuses the handshake
# naming that revision; then every request carries the revision in _meta and in the
# headers, and there is no session to end.
#
# Every request goes through Crm::AiTools::HttpClient: the same SSRF rules, 5 seconds and
# 100 KB each, POST without redirects, and TOTAL_TIMEOUT in all. The answer may be JSON or a
# stream of events (text/event-stream); the reading stops at the answer to the request.
# The client does not use RubyLLM::MCP, whose HTTP does not pass through those rules.
# Servers with only the older HTTP+SSE transport (GET /sse) are not supported.
#
# Errors are Crm::AiTools::HttpClient::Error: the codes of HttpClient, the HTTP statuses
# (unauthorized, rate_limited, server_error) and "protocol" for an answer that is not MCP.
class Crm::AiTools::McpClient
  PROTOCOL_VERSION = '2025-11-25'.freeze
  SUPPORTED_VERSIONS = %w[2025-11-25 2025-06-18 2025-03-26 2024-11-05].freeze
  STATELESS_VERSION = '2026-07-28'.freeze
  UNSUPPORTED_VERSION = -32_022
  CLIENT_INFO = { name: 'Chatwoot', version: '1.0' }.freeze
  TOTAL_TIMEOUT = 10.seconds
  CLOSE_TIMEOUT = 2.seconds
  MAX_PAGES = 3
  MAX_TOOLS = 100
  # Mcp-Session-Id and Mcp-Name go back in a header: visible ASCII only.
  HEADER_VALUE = /\A[\x21-\x7E]{1,256}\z/

  class ProtocolError < Crm::AiTools::HttpClient::Error
    def code
      'protocol'
    end
  end

  class StatusError < Crm::AiTools::HttpClient::Error
    def initialize(status)
      @status = status
      super("http #{status}")
    end

    def code
      case @status
      when 401, 403 then 'unauthorized'
      when 429 then 'rate_limited'
      when 500.. then 'server_error'
      else 'protocol'
      end
    end
  end

  def initialize(tool)
    @tool = tool
    @next_id = 0
  end

  def list_tools
    session do
      tools = []
      cursor = nil
      MAX_PAGES.times do
        result = request('tools/list', cursor ? { cursor: cursor } : {})
        tools.concat(Array(result['tools']).grep(Hash))
        cursor = result['nextCursor'].presence
        break if cursor.nil? || tools.size >= MAX_TOOLS
      end
      tools.first(MAX_TOOLS)
    end
  end

  def call_tool(name, arguments)
    session { request('tools/call', { name: name, arguments: arguments }) }
  end

  private

  def session
    Timeout.timeout(TOTAL_TIMEOUT, Crm::AiTools::HttpClient::TimeoutError) do
      start
      yield
    end
  ensure
    close
  end

  # Outside TOTAL_TIMEOUT, so that a use that ran out of time still ends its session.
  def close
    return unless @session_id

    Timeout.timeout(CLOSE_TIMEOUT, Crm::AiTools::HttpClient::TimeoutError) do
      Crm::AiTools::HttpClient.new(method: 'DELETE', url: @tool.url, headers: headers({}).except('Content-Type'),
                                   sensitive: @tool.sensitive_headers).perform
    end
  rescue Crm::AiTools::HttpClient::Error
    nil
  ensure
    @session_id = nil
  end

  def start
    message = exchange('initialize', { protocolVersion: PROTOCOL_VERSION, capabilities: {}, clientInfo: CLIENT_INFO })
    return @stateless = true if stateless_only?(message['error'])

    version = result_of(message)['protocolVersion']
    raise ProtocolError, 'protocol version' unless SUPPORTED_VERSIONS.include?(version)

    @version = version
    post({ jsonrpc: '2.0', method: 'notifications/initialized' })
  end

  def stateless_only?(error)
    return false unless error.is_a?(Hash) && error['code'] == UNSUPPORTED_VERSION

    supported = error['data'].is_a?(Hash) ? Array(error['data']['supported']) : []
    supported.include?(STATELESS_VERSION)
  end

  def request(method, params)
    result_of(exchange(method, params))
  end

  def exchange(method, params)
    @next_id += 1
    id = @next_id
    params = params.merge(_meta: stateless_meta) if @stateless
    reply_in(post({ jsonrpc: '2.0', id: id, method: method, params: params }, id), id) || raise(ProtocolError, 'no answer')
  end

  def result_of(message)
    raise ProtocolError, 'error answer' if message.key?('error')
    raise ProtocolError, 'no result' unless message['result'].is_a?(Hash)

    message['result']
  end

  def post(payload, id = nil)
    response = Crm::AiTools::HttpClient.new(method: 'POST', url: @tool.url, headers: headers(payload), body: JSON.generate(payload),
                                            sensitive: @tool.sensitive_headers, stop_when: id && ->(text) { reply_in_stream(text, id) }).perform
    # A refused request may still bring its JSON-RPC error (an unsupported revision, for example).
    raise StatusError, response.status unless (200..299).cover?(response.status) || (response.status == 400 && id && reply_in(response, id))

    keep_session(response.session_id)
    response
  end

  def headers(payload)
    list = { 'Accept' => 'application/json, text/event-stream', 'Content-Type' => 'application/json' }
    list.merge!(@stateless ? stateless_headers(payload) : { 'MCP-Protocol-Version' => @version, 'Mcp-Session-Id' => @session_id }.compact)
    list.merge(@tool.auth_headers)
  end

  def stateless_headers(payload)
    name = payload.dig(:params, :name).to_s
    { 'MCP-Protocol-Version' => STATELESS_VERSION, 'Mcp-Method' => payload[:method], 'Mcp-Name' => (name if HEADER_VALUE.match?(name)) }.compact
  end

  def stateless_meta
    { 'io.modelcontextprotocol/protocolVersion' => STATELESS_VERSION, 'io.modelcontextprotocol/clientInfo' => CLIENT_INFO,
      'io.modelcontextprotocol/clientCapabilities' => {} }
  end

  # The server names the session in the answer to initialize; it goes back in every request.
  def keep_session(value)
    return if @session_id || @stateless || value.nil?
    raise ProtocolError, 'session id' unless HEADER_VALUE.match?(value)

    @session_id = value
  end

  def reply_in(response, id)
    return reply_in_stream(response.body, id) if response.content_type == 'text/event-stream'

    find_reply(JSON.parse(response.body.to_s), id)
  rescue JSON::ParserError
    nil
  end

  # Events are separated by a blank line; the data lines of one event form one JSON message.
  def reply_in_stream(text, id)
    text.to_s.split(/\r?\n\r?\n/).each do |event|
      data = event.lines.filter_map { |line| line.chomp.delete_prefix('data:').delete_prefix(' ') if line.start_with?('data:') }
      next if data.empty?

      message = find_reply(JSON.parse(data.join("\n")), id)
      return message if message
    rescue JSON::ParserError
      next
    end
    nil
  end

  def find_reply(payload, id)
    Array.wrap(payload).find { |message| message.is_a?(Hash) && message['id'] == id && (message.key?('result') || message.key?('error')) }
  end
end
