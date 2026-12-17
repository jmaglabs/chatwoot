# Protocolo MCP (JSON-RPC 2.0) sobre Streamable HTTP, sem sessão e só com
# respostas JSON (sem SSE).
#
# Versões: a atual (2026-07-28, sem handshake: cada pedido traz a versão em
# params._meta e nos cabeçalhos MCP-Protocol-Version, Mcp-Method e Mcp-Name) e as
# anteriores (2025-11-25, 2025-06-18 e 2025-03-26, com initialize), para os
# clientes que ainda não mudaram. Uma mensagem por POST (sem lote).
class Mcp::Server
  LATEST_VERSION = '2026-07-28'.freeze
  LEGACY_VERSIONS = %w[2025-11-25 2025-06-18 2025-03-26].freeze
  SUPPORTED_VERSIONS = [LATEST_VERSION, *LEGACY_VERSIONS].freeze
  META_VERSION = 'io.modelcontextprotocol/protocolVersion'.freeze
  INSTRUCTIONS = 'Chatwoot inbox bot. Start with list_inboxes and list_conversations (status pending = the bot is in charge). ' \
                 'Read a conversation with get_conversation before replying with send_message. Use handoff_to_human when a ' \
                 'person must take over; after that, only private notes are allowed.'.freeze

  Response = Struct.new(:status, :body)

  def initialize(bot:, headers:, remote_ip: nil)
    @bot = bot
    @headers = headers
    @remote_ip = remote_ip
  end

  def handle(payload)
    return error_response(nil, -32_600, 'Invalid Request: send one JSON-RPC message per POST', 400) unless payload.is_a?(Hash)
    return Response.new(202, nil) if payload['method'].blank? && payload.key?('id') # resposta do cliente

    read_message(payload)
    error = validate_message(payload)
    return error if error
    return Response.new(202, nil) unless payload.key?('id') # notificação

    dispatch
  end

  private

  def read_message(payload)
    @id = payload['id']
    @method = payload['method'].to_s
    @params = payload['params'].is_a?(Hash) ? payload['params'] : {}
  end

  def validate_message(payload)
    return error_response(@id, -32_600, 'Invalid Request', 400) if @method.blank? || payload['jsonrpc'] != '2.0'

    check_version
  end

  def modern?
    @params.dig('_meta', META_VERSION).present?
  end

  def check_version
    modern? ? check_modern_headers : check_legacy_header
  end

  def check_modern_headers
    version = @params.dig('_meta', META_VERSION)
    return unsupported_version(version) unless SUPPORTED_VERSIONS.include?(version)
    return header_mismatch('MCP-Protocol-Version', version) if header('MCP-Protocol-Version') != version
    return header_mismatch('Mcp-Method', @method) if header('Mcp-Method') != @method
    return unless @method == 'tools/call'

    header_mismatch('Mcp-Name', @params['name'].to_s) if header('Mcp-Name') != @params['name'].to_s
  end

  def check_legacy_header
    version = header('MCP-Protocol-Version')
    return if version.blank? || SUPPORTED_VERSIONS.include?(version)

    unsupported_version(version)
  end

  def dispatch
    case @method
    when 'initialize' then result(initialize_result)
    when 'ping' then result({})
    when 'server/discover' then result(discover_result)
    when 'tools/list' then result(tools_list_result)
    when 'tools/call' then call_tool
    else error_response(@id, -32_601, "Method not found: #{@method}", modern? ? 404 : 200)
    end
  end

  def initialize_result
    requested = @params['protocolVersion'].to_s
    { protocolVersion: LEGACY_VERSIONS.include?(requested) ? requested : LEGACY_VERSIONS.first,
      capabilities: { tools: { listChanged: false } }, serverInfo: server_info, instructions: INSTRUCTIONS }
  end

  def discover_result
    { supportedVersions: SUPPORTED_VERSIONS, capabilities: { tools: {} }, instructions: INSTRUCTIONS }.merge(cacheable)
  end

  # While the account's agent_bots module is off, no tool is listed or run.
  def tools_list_result
    { tools: module_enabled? ? Mcp::ToolDefinitions::TOOLS : [] }.merge(modern? ? cacheable : {})
  end

  def module_enabled?
    AccountModules.enabled?(@bot.account, 'agent_bots')
  end

  def module_disabled_result
    message = I18n.t('errors.account_modules.disabled', module: AccountModules.label('agent_bots', locale: :en), locale: :en)
    result(content: [{ type: 'text', text: message }], isError: true)
  end

  def cacheable
    { ttlMs: 300_000, cacheScope: 'private' }
  end

  def call_tool
    name = @params['name'].to_s
    return error_response(@id, -32_602, "Unknown tool: #{name}", 200) unless Mcp::ToolDefinitions::NAMES.include?(name)
    return module_disabled_result unless module_enabled?

    tools = Mcp::Tools.new(@bot)
    data = tools.call(name, @params['arguments'])
    audit(name, tools, success: true)
    result(content: [{ type: 'text', text: data.to_json }], structuredContent: data, isError: false)
  rescue Mcp::Tools::Error, ActiveRecord::RecordInvalid => e
    audit(name, tools, success: false)
    result(content: [{ type: 'text', text: e.message }], isError: true)
  rescue StandardError => e
    Rails.logger.error("MCP tool #{name} failed: #{e.class}")
    audit(name, tools, success: false)
    result(content: [{ type: 'text', text: 'Internal error while running the tool' }], isError: true)
  end

  # A failing audit write must not turn into an exception report: it would carry
  # the request (message text, contact data) to the error tracker.
  def audit(name, tools, success:)
    AuditLogs::Recorder.mcp_call(@bot, tool: name, success: success, conversation_id: tools&.conversation_id, ip: @remote_ip)
  rescue StandardError => e
    Rails.logger.error("MCP audit for #{name} failed: #{e.class}")
  end

  def server_info
    { name: 'chatwoot', title: 'Chatwoot', version: Chatwoot.config[:version].to_s }
  end

  def result(data)
    data = data.merge(resultType: 'complete', _meta: { 'io.modelcontextprotocol/serverInfo' => server_info }) if modern?
    Response.new(200, { jsonrpc: '2.0', id: @id, result: data })
  end

  def unsupported_version(requested)
    error_response(@id, -32_022, 'Unsupported protocol version', 400, supported: SUPPORTED_VERSIONS, requested: requested)
  end

  def header_mismatch(name, expected)
    error_response(@id, -32_020, "Header mismatch: #{name} must be '#{expected}'", 400)
  end

  def error_response(id, code, message, status, data = nil)
    error = { code: code, message: message }
    error[:data] = data if data
    Response.new(status, { jsonrpc: '2.0', id: id, error: error })
  end

  def header(name)
    @headers[name].to_s.presence
  end
end
