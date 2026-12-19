require 'rails_helper'

# Crm::AiTools::HttpCall and the client under it (Crm::AiTools::HttpClient), against fake servers (WebMock).
RSpec.describe Crm::AiTools::HttpCall do
  include_context 'with CRM AI account key encryption'

  let(:json) { { 'Content-Type' => 'application/json; charset=utf-8' } }
  let(:tool) { create(:crm_ai_tool) }
  let(:order_url) { 'https://api.example.com/orders/A1' }

  before do
    allow(Resolv).to receive(:getaddresses).and_call_original
    allow(Resolv).to receive(:getaddresses).with('api.example.com').and_return(['93.184.216.34'])
    allow(Resolv).to receive(:getaddresses).with('other.example.com').and_return(['93.184.216.35'])
    allow(Resolv).to receive(:getaddresses).with('inside.example.com').and_return(['10.0.0.7'])
  end

  def call(record = tool, arguments = { 'order_id' => 'A1' })
    described_class.new(record, arguments).perform
  end

  it 'sends the token and returns the answer of the other system' do
    stub = stub_request(:get, order_url)
           .with(headers: { 'Authorization' => 'Bearer token-ficticio-abcd', 'User-Agent' => 'Chatwoot-AiTool/1.0' })
           .to_return(status: 200, body: '{"status":"enviado"}', headers: json)

    outcome = call

    expect(stub).to have_been_requested
    expect(outcome).to have_attributes(status: 'ok', http_status: 200, content_type: 'application/json', body: '{"status":"enviado"}',
                                       missing: nil)
    expect(outcome.latency_ms).to be >= 0
    expect(outcome).not_to be_failed
  end

  it 'sends nothing when a required value is missing' do
    outcome = call(tool, {})

    expect(outcome).to have_attributes(status: 'missing_arguments', missing: ['order_id'], http_status: nil)
    expect(outcome).not_to be_failed
    expect(a_request(:any, /example/)).not_to have_been_made
  end

  it 'sends the filled body template in a POST' do
    record = create(:crm_ai_tool, :action, account: tool.account)
    stub = stub_request(:post, 'https://api.example.com/orders/A1/cancel')
           .with(body: { reason: 'atraso', notify: true }.to_json, headers: { 'Content-Type' => 'application/json' })
           .to_return(status: 204)

    expect(call(record, 'order_id' => 'A1', 'reason' => 'atraso')).to have_attributes(status: 'ok', http_status: 204, body: '')
    expect(stub).to have_been_requested
  end

  it 'tells answers the AI may use from failures' do
    { 404 => 'client_error', 422 => 'client_error', 401 => 'unauthorized', 403 => 'unauthorized', 429 => 'rate_limited',
      500 => 'server_error', 503 => 'server_error' }.each do |code, status|
      stub_request(:get, order_url).to_return(status: code, body: '{"error":"x"}', headers: json)

      outcome = call
      expect(outcome.status).to eq(status)
      expect(outcome.failed?).to eq(status != 'client_error')
    end
  end

  it 'fails on timeouts, connection errors, large or binary answers' do
    stub_request(:get, order_url).to_timeout
    expect(call.status).to eq('timeout')

    stub_request(:get, order_url).to_raise(Errno::ECONNREFUSED)
    expect(call.status).to eq('connection')

    stub_request(:get, order_url).to_return(status: 200, body: 'x' * (Crm::AiTools::HttpClient::MAX_BYTES + 1), headers: json)
    expect(call.status).to eq('too_large')

    stub_request(:get, order_url).to_return(status: 200, body: 'PDF', headers: { 'Content-Type' => 'application/pdf' })
    expect(call.status).to eq('not_text')
  end

  it 'never reaches internal addresses, even through DNS or a redirect' do
    inside = create(:crm_ai_tool, account: tool.account, url: 'https://inside.example.com/orders/{{order_id}}')
    expect(call(inside).status).to eq('unsafe_url')

    stub_request(:get, order_url).to_return(status: 302, headers: { 'Location' => 'https://169.254.169.254/latest/meta-data' })
    expect(call.status).to eq('unsafe_url')
    expect(a_request(:any, /169\.254/)).not_to have_been_made
  end

  it 'drops the token when a GET is redirected to another server and never follows a POST' do
    stub_request(:get, order_url).to_return(status: 302, headers: { 'Location' => 'https://other.example.com/orders/A1' })
    moved = stub_request(:get, 'https://other.example.com/orders/A1').to_return(status: 200, body: '{}', headers: json)

    expect(call.status).to eq('ok')
    expect(moved).to have_been_requested
    expect(a_request(:get, 'https://other.example.com/orders/A1').with { |request| request.headers.key?('Authorization') })
      .not_to have_been_made

    record = create(:crm_ai_tool, :action, account: tool.account)
    stub_request(:post, 'https://api.example.com/orders/A1/cancel').to_return(status: 307, headers: { 'Location' => 'https://other.example.com/x' })
    expect(call(record).status).to eq('redirect')
    expect(a_request(:post, 'https://other.example.com/x')).not_to have_been_made
  end
end
