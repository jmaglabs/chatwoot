require 'rails_helper'

RSpec.describe MetaCapi::Client do
  let(:client) { described_class.new('EAAsecret') }
  let(:events_url) { 'https://graph.facebook.com/v27.0/111222333444/events' }

  it 'sends events with the token in the header only, never in the URL or body' do
    body_ok = lambda do |request|
      body = JSON.parse(request.body)
      body['data'].is_a?(Array) && body['test_event_code'] == 'TEST1' && request.body.exclude?('EAAsecret')
    end
    stub = stub_request(:post, events_url).with(headers: { 'Authorization' => 'Bearer EAAsecret' }, &body_ok)
                                          .to_return(status: 200, body: { events_received: 1, fbtrace_id: 'Atrace' }.to_json)

    result = client.send_events('111222333444', [{ event_name: 'LeadSubmitted' }], test_event_code: 'TEST1')

    expect(stub).to have_been_requested
    expect(result).to have_attributes(ok: true, status: 200, fbtrace_id: 'Atrace')
  end

  it 'leaves the test code out when there is none' do
    without_code = ->(request) { !JSON.parse(request.body).key?('test_event_code') }
    stub = stub_request(:post, events_url).with(&without_code).to_return(status: 200, body: '{}')

    client.send_events('111222333444', [{ event_name: 'LeadSubmitted' }])

    expect(stub).to have_been_requested
  end

  it 'reads Meta errors' do
    stub_request(:post, events_url).to_return(
      status: 400,
      body: { error: { message: 'No WABA associated', code: 100, error_subcode: 2_804_132, fbtrace_id: 'Btrace' } }.to_json
    )

    result = client.send_events('111222333444', [])

    expect(result).to have_attributes(ok: false, status: 400, error_code: 100, error_subcode: 2_804_132,
                                      error_message: 'No WABA associated', fbtrace_id: 'Btrace')
    expect(result.retryable?).to be(false)
  end

  it 'marks refused tokens, missing permissions and retryable errors' do
    expect(described_class::Result.new(status: 400, error_code: 190)).to be_token_refused
    expect(described_class::Result.new(status: 403, error_code: 200)).to be_permission_missing
    expect(described_class::Result.new(status: 500)).to be_retryable
    expect(described_class::Result.new(status: 400, error_code: 17)).to be_retryable
  end

  it 'turns network errors into a result' do
    stub_request(:post, events_url).to_timeout

    result = client.send_events('111222333444', [])

    expect(result).to have_attributes(ok: false, status: nil)
    expect(result).to be_network_error
    expect(result).to be_retryable
  end

  it 'never shows the token in an error message' do
    stub_request(:get, 'https://graph.facebook.com/v27.0/me/permissions')
      .to_return(status: 400, body: { error: { message: 'Bad token EAAsecret', code: 190 } }.to_json)

    expect(client.get('/me/permissions').error_message).to eq('Bad token [FILTRADO]')
  end
end
