require 'rails_helper'

# Crm::AiTools::McpCall against a fake MCP server (spec/support/crm_ai_mcp_server.rb): no network.
RSpec.describe Crm::AiTools::McpCall do
  include_context 'with CRM AI account key encryption'

  let(:server) { CrmAiMcpServer.new }
  let(:record) { create(:crm_ai_tool, :mcp) }

  before do
    allow(Resolv).to receive(:getaddresses).and_call_original
    allow(Resolv).to receive(:getaddresses).with('mcp.example.com').and_return(['93.184.216.40'])
    stub_request(:post, 'https://mcp.example.com/mcp').to_rack(server)
  end

  def call(name = 'get_order', arguments = { 'order_id' => 'A1' })
    described_class.new(record, name, arguments).perform
  end

  it 'calls the tool and returns its text' do
    outcome = call

    expect(outcome).to have_attributes(status: 'ok', body: 'Chamou get_order', content_type: 'text/plain', http_status: nil, missing: nil)
    expect(outcome.latency_ms).to be >= 0
  end

  it 'sends only the parameters of the schema, with long texts cut' do
    call('cancel_order', { 'order_id' => " A1 \n", 'reason' => 'x' * 3000, 'admin' => true })

    arguments = server.calls('tools/call').first[:message].dig('params', 'arguments')
    expect(arguments.keys).to eq(%w[order_id reason])
    expect(arguments['order_id']).to eq('A1')
    expect(arguments['reason'].size).to eq(described_class::MAX_VALUE)
  end

  it 'sends nothing when a required value is missing' do
    outcome = call('get_order', { 'order_id' => '' })

    expect(outcome).to have_attributes(status: 'missing_arguments', missing: ['order_id'])
    expect(server.requests).to be_empty
  end

  it 'refuses a tool the administrator did not allow' do
    expect(call('delete_everything', {}).status).to eq('protocol')
    expect(server.requests).to be_empty
  end

  it 'gives a failure of the tool to the AI as an answer' do
    server.call_result = { content: [{ type: 'text', text: 'Pedido não encontrado' }], isError: true }

    expect(call).to have_attributes(status: 'client_error', body: 'Pedido não encontrado')
  end

  it 'joins text parts and names the others' do
    server.call_result = { content: [{ type: 'text', text: 'Pedido A1' }, { type: 'image', data: 'AAAA', mimeType: 'image/png' },
                                     { type: 'resource', resource: { uri: 'file:///a', text: 'Enviado' } }] }

    expect(call.body).to eq("Pedido A1\n\n[image]\n\nEnviado")
  end

  it 'uses the structured content when there is no text' do
    server.call_result = { content: [], structuredContent: { status: 'enviado' } }

    expect(call.body).to eq('{"status":"enviado"}')
  end

  it 'turns a failure of the server into a status' do
    server.token = 'outro-token'

    expect(call).to have_attributes(status: 'unauthorized', body: nil)
  end
end
