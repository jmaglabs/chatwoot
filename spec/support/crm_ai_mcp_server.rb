# A small MCP server for the specs of the tools of the AI agents (Crm::AiTools::McpClient),
# served through WebMock's to_rack: no network. It speaks the initialize handshake with a
# session, or only the stateless revision 2026-07-28 (stateless: true), and answers in JSON
# or in an event stream (stream: true). Everything it received stays in #requests.
class CrmAiMcpServer
  SESSION = 'sessao-ficticia-1'.freeze

  attr_accessor :tools, :token, :stream, :stateless, :call_result, :version, :page_size
  attr_reader :requests

  def initialize
    @tools = []
    @requests = []
    @version = '2025-06-18'
    @call_result = nil
  end

  def call(env)
    message = JSON.parse(env['rack.input'].read)
    @requests << { message: message, session: env['HTTP_MCP_SESSION_ID'], version: env['HTTP_MCP_PROTOCOL_VERSION'],
                   authorization: env['HTTP_AUTHORIZATION'], method_header: env['HTTP_MCP_METHOD'] }
    return [401, { 'Content-Type' => 'application/json' }, ['{}']] if token && env['HTTP_AUTHORIZATION'] != "Bearer #{token}"
    return [202, {}, []] unless message['id']

    answer(message, env)
  end

  def calls(method)
    requests.select { |request| request[:message]['method'] == method }
  end

  private

  def answer(message, env)
    return unsupported(message) if stateless && message['method'] == 'initialize'
    return [400, { 'Content-Type' => 'application/json' }, ['{}']] unless stateless || message['method'] == 'initialize' || session?(env)

    reply(message, result_of(message))
  end

  def session?(env)
    env['HTTP_MCP_SESSION_ID'] == SESSION
  end

  def result_of(message)
    case message['method']
    when 'initialize' then { protocolVersion: version, capabilities: { tools: {} }, serverInfo: { name: 'Pedidos', version: '1.0' } }
    when 'tools/list' then tools_page(message.dig('params', 'cursor').to_i)
    when 'tools/call' then call_result || { content: [{ type: 'text', text: "Chamou #{message.dig('params', 'name')}" }], isError: false }
    end
  end

  def tools_page(start)
    size = page_size || tools.size
    page = { tools: tools[start, size] || [] }
    page[:nextCursor] = (start + size).to_s if start + size < tools.size
    page
  end

  def unsupported(message)
    body = { jsonrpc: '2.0', id: message['id'], error: { code: -32_022, message: 'Unsupported protocol version',
                                                         data: { supported: ['2026-07-28'] } } }
    [400, { 'Content-Type' => 'application/json' }, [JSON.generate(body)]]
  end

  def reply(message, result)
    body = { jsonrpc: '2.0', id: message['id'] }
    body.merge!(result ? { result: result } : { error: { code: -32_601, message: 'Method not found' } })
    headers = message['method'] == 'initialize' && !stateless ? { 'Mcp-Session-Id' => SESSION } : {}
    return [200, headers.merge('Content-Type' => 'application/json'), [JSON.generate(body)]] unless stream

    events = "event: message\ndata: #{JSON.generate({ jsonrpc: '2.0', method: 'notifications/progress', params: {} })}\n\n" \
             "event: message\ndata: #{JSON.generate(body)}\n\n"
    [200, headers.merge('Content-Type' => 'text/event-stream'), [events]]
  end
end
