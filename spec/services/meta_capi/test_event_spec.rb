require 'rails_helper'

RSpec.describe MetaCapi::TestEvent do
  include_context 'with the Meta CAPI module on'

  let(:dataset) { create(:crm_meta_dataset) }
  let(:connection) { create(:crm_meta_connection, :configured, account: dataset.account, test_event_code: 'TEST42') }
  let(:url) { 'https://graph.facebook.com/v27.0/111222333444/events' }

  it 'sends one LeadSubmitted with a made-up click and the test code' do
    sent = nil
    stub_request(:post, url).with { |request| sent = JSON.parse(request.body) }.to_return(status: 200, body: '{"events_received":1}')

    outcome = described_class.new(connection: connection, dataset: dataset).perform

    expect(outcome.ok).to be(true)
    expect(sent['test_event_code']).to eq('TEST42')
    event = sent['data'].sole
    expect(event).to include('event_name' => 'LeadSubmitted', 'action_source' => 'business_messaging', 'messaging_channel' => 'whatsapp')
    expect(event['event_id']).to start_with("cw-#{connection.account_id}-test-")
    expect(event['user_data']).to match('whatsapp_business_account_id' => '123456789', 'ctwa_clid' => start_with('TEST-'))
    expect(connection.reload).to have_attributes(last_test_status: 'ok')
  end

  it 'does not send without a test code' do
    connection.update!(test_event_code: nil)

    outcome = described_class.new(connection: connection, dataset: dataset).perform

    expect(outcome.ok).to be(false)
    expect(connection.reload.last_test_status).to eq('failed')
    expect(a_request(:any, /graph\.facebook\.com/)).not_to have_been_made
  end

  it 'does not send before the data terms are accepted' do
    connection.update!(terms_version: nil, terms_accepted_at: nil)

    outcome = described_class.new(connection: connection, dataset: dataset).perform

    expect(outcome).to have_attributes(ok: false, message: CrmMetaConnection.error_text(:terms_required))
    expect(a_request(:any, /graph\.facebook\.com/)).not_to have_been_made
  end

  it 'does not send while the account module is off' do
    allow(MetaCapi::Gate).to receive(:module_on?).and_return(false)

    expect(described_class.new(connection: connection, dataset: dataset).perform.ok).to be(false)
    expect(a_request(:any, /graph\.facebook\.com/)).not_to have_been_made
  end

  it 'explains the dataset without a WABA link (subcode 2804132)' do
    stub_request(:post, url).to_return(status: 400, body: { error: { message: 'x', code: 100, error_subcode: 2_804_132 } }.to_json)

    outcome = described_class.new(connection: connection, dataset: dataset).perform

    expect(outcome.ok).to be(false)
    expect(outcome.message).to eq(CrmMetaConnection.error_text(:dataset_not_linked))
  end
end
