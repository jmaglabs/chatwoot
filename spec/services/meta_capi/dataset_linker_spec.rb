require 'rails_helper'

RSpec.describe MetaCapi::DatasetLinker do
  let(:dataset) { create(:crm_meta_dataset, dataset_id: nil) }
  let(:connection) { create(:crm_meta_connection, :configured, account: dataset.account) }
  let(:url) { 'https://graph.facebook.com/v27.0/123456789/dataset' }

  it 'uses the dataset Meta already has for the WABA' do
    stub_request(:get, url).to_return(status: 200, body: { data: [{ id: '555666777888' }] }.to_json)

    outcome = described_class.new(connection: connection, dataset: dataset).perform

    expect(outcome).to have_attributes(ok: true, dataset_id: '555666777888')
    expect(dataset.reload).to have_attributes(dataset_id: '555666777888')
    expect(dataset.linked_at).to be_present
    expect(a_request(:post, url)).not_to have_been_made
  end

  it 'creates one when the WABA has none' do
    stub_request(:get, url).to_return(status: 200, body: { data: [] }.to_json)
    stub_request(:post, url).to_return(status: 200, body: { id: '999888777666' }.to_json)

    outcome = described_class.new(connection: connection, dataset: dataset).perform

    expect(outcome.ok).to be(true)
    expect(dataset.reload.dataset_id).to eq('999888777666')
  end

  it 'reports Meta errors without changing the dataset' do
    stub_request(:get, url).to_return(status: 403, body: { error: { message: 'Missing permission', code: 200 } }.to_json)

    outcome = described_class.new(connection: connection, dataset: dataset).perform

    expect(outcome).to have_attributes(ok: false, message: 'Missing permission')
    expect(dataset.reload.dataset_id).to be_nil
  end

  it 'refuses inboxes that cannot send' do
    waha_inbox = Inbox.new(account: dataset.account, channel: Channel::Whatsapp.new(provider: 'waha', provider_config: {}))
    waha_dataset = CrmMetaDataset.new(account: dataset.account, inbox: waha_inbox)

    outcome = described_class.new(connection: connection, dataset: waha_dataset).perform

    expect(outcome.ok).to be(false)
    expect(a_request(:any, /graph\.facebook\.com/)).not_to have_been_made
  end
end
