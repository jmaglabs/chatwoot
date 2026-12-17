require 'rails_helper'

RSpec.describe Integrations::ExternalContactLookup::Client do
  let(:endpoint) { 'https://crm.example.com/api/lookup' }
  let(:client) { described_class.new(endpoint_url: endpoint, token: 'token-ficticio-123') }
  let(:json_headers) { { 'Content-Type' => 'application/json; charset=utf-8' } }

  before do
    allow(Resolv).to receive(:getaddresses).and_call_original
    allow(Resolv).to receive(:getaddresses).with('crm.example.com').and_return(['93.184.216.34'])
    allow(Resolv).to receive(:getaddresses).with('other.example.com').and_return(['93.184.216.35'])
  end

  def error_code
    yield
  rescue described_class::Error => e
    e.code
  end

  it 'sends the token and the contact data and returns the body' do
    stub = stub_request(:get, "#{endpoint}?phone=%2B5541999990000&email=maria%40example.com")
           .with(headers: { 'Authorization' => 'Bearer token-ficticio-123', 'Accept' => 'application/json' })
           .to_return(status: 200, body: '{"found":true,"name":"Maria"}', headers: json_headers)

    response = client.get(phone: '+5541999990000', email: 'maria@example.com', identifier: nil)

    expect(stub).to have_been_requested
    expect(response.status).to eq(200)
    expect(response.body).to eq('{"found":true,"name":"Maria"}')
  end

  it 'keeps the query string of the configured URL' do
    client = described_class.new(endpoint_url: "#{endpoint}?source=chatwoot", token: 't')
    stub = stub_request(:get, "#{endpoint}?source=chatwoot&identifier=CLI-1")
           .to_return(status: 200, body: '{"found":false}', headers: json_headers)

    client.get(identifier: 'CLI-1')

    expect(stub).to have_been_requested
  end

  it 'reports a rejected token' do
    stub_request(:get, /crm.example.com/).to_return(status: 401, body: 'no')
    expect(error_code { client.get(phone: '+5541999990000') }).to eq('unauthorized')

    stub_request(:get, /crm.example.com/).to_return(status: 403, body: 'no')
    expect(error_code { client.get(phone: '+5541999990000') }).to eq('unauthorized')
  end

  it 'reports other HTTP errors with the status' do
    stub_request(:get, /crm.example.com/).to_return(status: 500, body: 'erro')

    expect { client.get(phone: '+5541999990000') }.to raise_error(described_class::HttpStatusError) { |error|
      expect(error.status).to eq(500)
      expect(error.code).to eq('http_status')
    }
  end

  it 'reports timeouts and connection failures' do
    stub_request(:get, /crm.example.com/).to_timeout
    expect(error_code { client.get(phone: '+5541999990000') }).to eq('timeout')

    stub_request(:get, /crm.example.com/).to_raise(Errno::ECONNREFUSED)
    expect(error_code { client.get(phone: '+5541999990000') }).to eq('connection')
  end

  it 'stops after 5 seconds in total' do
    allow(Timeout).to receive(:timeout).with(5.seconds, described_class::TimeoutError).and_raise(described_class::TimeoutError)

    expect(error_code { client.get(phone: '+5541999990000') }).to eq('timeout')
  end

  it 'refuses answers that are not JSON' do
    stub_request(:get, /crm.example.com/).to_return(status: 200, body: '<html></html>', headers: { 'Content-Type' => 'text/html' })

    expect(error_code { client.get(phone: '+5541999990000') }).to eq('not_json')
  end

  it 'refuses answers over 100 KB' do
    stub_request(:get, /crm.example.com/).to_return(status: 200, body: '{}', headers: json_headers.merge('Content-Length' => '200000'))
    expect(error_code { client.get(phone: '+5541999990000') }).to eq('too_large')

    stub_request(:get, /crm.example.com/).to_return(status: 200, body: "{\"a\":\"#{'x' * 110_000}\"}", headers: json_headers)
    expect(error_code { client.get(phone: '+5541999990000') }).to eq('too_large')
  end

  it 'refuses http, internal and metadata endpoints before any request' do
    %w[
      http://crm.example.com/api/lookup
      https://127.0.0.1/api/lookup
      https://169.254.169.254/latest/meta-data/
      https://metadata.google.internal/computeMetadata/v1/
    ].each do |url|
      expect(error_code { described_class.new(endpoint_url: url, token: 't').get(phone: '+5541999990000') }).to eq('unsafe_url'), url
    end
    expect(a_request(:any, /.*/)).not_to have_been_made
  end

  it 'refuses a host name that resolves to a private address' do
    allow(Resolv).to receive(:getaddresses).with('crm.example.com').and_return(['10.0.0.7'])

    expect(error_code { client.get(phone: '+5541999990000') }).to eq('unsafe_url')
    expect(a_request(:any, /.*/)).not_to have_been_made
  end

  it 'refuses redirects to internal addresses, metadata and http' do
    [
      'https://10.0.0.1/lookup',
      'https://169.254.169.254/latest/meta-data/',
      'https://metadata.google.internal/computeMetadata/v1/',
      'http://crm.example.com/lookup',
      'https://crm.example.com:22/lookup'
    ].each do |location|
      stub_request(:get, /crm.example.com/).to_return(status: 302, headers: { 'Location' => location })

      expect(error_code { client.get(phone: '+5541999990000') }).to eq('unsafe_url'), location
    end
  end

  it 'follows up to 3 redirects' do
    stub_request(:get, "#{endpoint}?phone=%2B5541999990000").to_return(status: 302, headers: { 'Location' => '/r1' })
    stub_request(:get, 'https://crm.example.com/r1').to_return(status: 302, headers: { 'Location' => '/r2' })
    stub_request(:get, 'https://crm.example.com/r2').to_return(status: 302, headers: { 'Location' => '/r3' })
    stub_request(:get, 'https://crm.example.com/r3').to_return(status: 200, body: '{"found":false}', headers: json_headers)

    expect(client.get(phone: '+5541999990000').body).to eq('{"found":false}')
  end

  it 'stops at the 4th redirect' do
    stub_request(:get, "#{endpoint}?phone=%2B5541999990000").to_return(status: 302, headers: { 'Location' => '/r1' })
    stub_request(:get, 'https://crm.example.com/r1').to_return(status: 302, headers: { 'Location' => '/r2' })
    stub_request(:get, 'https://crm.example.com/r2').to_return(status: 302, headers: { 'Location' => '/r3' })
    stub_request(:get, 'https://crm.example.com/r3').to_return(status: 302, headers: { 'Location' => '/r4' })

    expect(error_code { client.get(phone: '+5541999990000') }).to eq('too_many_redirects')
    expect(a_request(:get, 'https://crm.example.com/r4')).not_to have_been_made
  end

  it 'does not send the token to another origin after a redirect' do
    redirected_headers = nil
    stub_request(:get, /crm.example.com/).to_return(status: 302, headers: { 'Location' => 'https://other.example.com/lookup' })
    stub_request(:get, 'https://other.example.com/lookup').with do |request|
      redirected_headers = request.headers.transform_keys(&:downcase)
      true
    end.to_return(status: 200, body: '{"found":false}', headers: json_headers)

    client.get(phone: '+5541999990000')

    expect(redirected_headers).not_to have_key('authorization')
  end
end
