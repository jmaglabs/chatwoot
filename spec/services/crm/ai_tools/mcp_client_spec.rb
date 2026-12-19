require 'rails_helper'

# Crm::AiTools::McpClient against a fake MCP server (spec/support/crm_ai_mcp_server.rb, WebMock to_rack): no network.
RSpec.describe Crm::AiTools::McpClient do
  include_context 'with CRM AI account key encryption'

  let(:server) { CrmAiMcpServer.new }
  let(:record) { create(:crm_ai_tool, :mcp) }
  let(:listed) do
    [{ name: 'get_order', description: 'Consulta um pedido.', annotations: { readOnlyHint: true },
       inputSchema: { type: 'object', properties: { order_id: { type: 'string' } }, required: ['order_id'] } },
     { name: 'cancel_order', description: 'Cancela um pedido.', inputSchema: { type: 'object', properties: {} } }]
  end

  before do
    allow(Resolv).to receive(:getaddresses).and_call_original
    allow(Resolv).to receive(:getaddresses).with('mcp.example.com').and_return(['93.184.216.40'])
    allow(Resolv).to receive(:getaddresses).with('inside.example.com').and_return(['10.0.0.7'])
    server.tools = listed
    server.token = 'token-ficticio-abcd'
    stub_request(:any, 'https://mcp.example.com/mcp').to_rack(server)
  end

  def client(tool = record)
    described_class.new(tool)
  end

  it 'opens a session and lists the tools of the server' do
    tools = client.list_tools

    expect(tools.pluck('name')).to eq(%w[get_order cancel_order])
    expect(tools.first.dig('annotations', 'readOnlyHint')).to be(true)
    expect(server.requests.pluck(:message).pluck('method')).to eq(%w[initialize notifications/initialized tools/list])
    initialize = server.calls('initialize').first
    expect(initialize[:message]['params']).to include('protocolVersion' => '2025-11-25', 'clientInfo' => { 'name' => 'Chatwoot', 'version' => '1.0' })
    expect(server.calls('tools/list').first).to include(session: CrmAiMcpServer::SESSION, version: '2025-06-18',
                                                        authorization: 'Bearer token-ficticio-abcd')
  end

  it 'reads the answer from a stream of events' do
    server.stream = true

    expect(client.list_tools.size).to eq(2)
  end

  it 'follows the pages of the list' do
    server.page_size = 1

    expect(client.list_tools.pluck('name')).to eq(%w[get_order cancel_order])
    expect(server.calls('tools/list').map { |request| request[:message].dig('params', 'cursor') }).to eq([nil, '1'])
  end

  it 'calls a tool with its arguments' do
    result = client.call_tool('get_order', { 'order_id' => 'A1' })

    expect(result).to include('content' => [{ 'type' => 'text', 'text' => 'Chamou get_order' }], 'isError' => false)
    expect(server.calls('tools/call').first[:message]['params']).to eq('name' => 'get_order', 'arguments' => { 'order_id' => 'A1' })
  end

  it 'speaks the stateless revision when the server only knows it' do
    server.stateless = true

    expect(client.list_tools.size).to eq(2)
    listing = server.calls('tools/list').first
    expect(listing).to include(version: '2026-07-28', session: nil, method_header: 'tools/list')
    expect(listing[:message].dig('params', '_meta', 'io.modelcontextprotocol/protocolVersion')).to eq('2026-07-28')
    expect(server.calls('notifications/initialized')).to be_empty
  end

  it 'sends the API key in its own header' do
    tool = create(:crm_ai_tool, :mcp, account: record.account, auth_type: 'header', auth_header_name: 'X-Api-Key', secret: 'chave-ficticia-1')
    server.token = nil
    client(tool).list_tools

    expect(a_request(:post, 'https://mcp.example.com/mcp').with(headers: { 'X-Api-Key' => 'chave-ficticia-1' })).to have_been_made.times(3)
    expect(server.closed.pluck(:api_key)).to eq(['chave-ficticia-1'])
  end

  it 'ends its session on the server when done, also after a call' do
    client.list_tools
    expect(server.closed).to eq([{ session: CrmAiMcpServer::SESSION, version: '2025-06-18', authorization: 'Bearer token-ficticio-abcd',
                                   api_key: nil }])

    client.call_tool('get_order', { 'order_id' => 'A1' })
    expect(server.closed.size).to eq(2)
    expect(server.calls('initialize').size).to eq(2)
  end

  it 'ends the session even when the use fails' do
    server.version = '2023-01-01'

    expect { client.list_tools }.to raise_error(described_class::ProtocolError)
    expect(server.closed.pluck(:session)).to eq([CrmAiMcpServer::SESSION])
  end

  it 'works with a server that cannot end sessions, or does not answer the end' do
    server.closable = false
    expect(client.list_tools.size).to eq(2)
    expect(server.closed.size).to eq(1)

    stub_request(:delete, 'https://mcp.example.com/mcp').to_timeout
    expect(client.list_tools.size).to eq(2)
  end

  it 'has no session to end in the stateless revision' do
    server.stateless = true
    client.list_tools

    expect(server.closed).to be_empty
    expect(a_request(:delete, 'https://mcp.example.com/mcp')).not_to have_been_made
  end

  it 'tells a refused token apart' do
    server.token = 'outro-token'

    expect { client.list_tools }.to raise_error(Crm::AiTools::HttpClient::Error) { |error| expect(error.code).to eq('unauthorized') }
  end

  it 'refuses answers that are not MCP' do
    stub_request(:post, 'https://mcp.example.com/mcp').to_return(status: 200, body: '<html>oi</html>', headers: { 'Content-Type' => 'text/html' })

    expect { client.list_tools }.to raise_error(described_class::ProtocolError)
  end

  it 'refuses an unknown protocol version' do
    server.version = '2023-01-01'

    expect { client.list_tools }.to raise_error(described_class::ProtocolError)
    expect(server.calls('tools/list')).to be_empty
  end

  it 'refuses a JSON-RPC error answer' do
    stub_request(:post, 'https://mcp.example.com/mcp').to_rack(->(env) { error_answer(env) })

    expect { client.list_tools }.to raise_error(described_class::ProtocolError) { |error| expect(error.code).to eq('protocol') }
  end

  it 'tells a server failure apart' do
    stub_request(:post, 'https://mcp.example.com/mcp').to_return(status: 503, body: '{}', headers: { 'Content-Type' => 'application/json' })

    expect { client.list_tools }.to raise_error(Crm::AiTools::HttpClient::Error) { |error| expect(error.code).to eq('server_error') }
  end

  it 'refuses a session id that cannot go back in a header' do
    stub_request(:post, 'https://mcp.example.com/mcp').to_rack(lambda do |env|
      message = JSON.parse(env['rack.input'].read)
      body = { jsonrpc: '2.0', id: message['id'], result: { protocolVersion: '2025-06-18', capabilities: {} } }
      [200, { 'Content-Type' => 'application/json', 'Mcp-Session-Id' => 'com espaco' }, [JSON.generate(body)]]
    end)

    expect { client.list_tools }.to raise_error(described_class::ProtocolError)
  end

  it 'never reaches an internal address' do
    record.update_columns(url: 'https://inside.example.com/mcp') # rubocop:disable Rails/SkipsModelValidations

    expect { client.list_tools }.to raise_error(Crm::AiTools::HttpClient::UnsafeUrlError)
    expect(a_request(:any, /inside/)).not_to have_been_made
  end

  def error_answer(env)
    message = JSON.parse(env['rack.input'].read)
    body = { jsonrpc: '2.0', id: message['id'], error: { code: -32_603, message: 'falhou' } }
    [200, { 'Content-Type' => 'application/json' }, [JSON.generate(body)]]
  end
end
