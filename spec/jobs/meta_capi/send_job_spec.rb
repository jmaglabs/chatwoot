require 'rails_helper'

RSpec.describe MetaCapi::SendJob do
  include_context 'with the Meta CAPI module on'

  let(:dataset) { create(:crm_meta_dataset) }
  let(:event) { create(:crm_conversion_event, account: dataset.account, inbox: dataset.inbox) }
  let(:url) { 'https://graph.facebook.com/v27.0/111222333444/events' }

  before { create(:crm_meta_connection, :configured, account: dataset.account, enabled: true) }

  it 'tries again later when Meta does not answer' do
    stub_request(:post, url).to_return(status: 502, body: '{}')

    expect { described_class.perform_now(event.id) }.to have_enqueued_job(described_class).with(event.id)
    expect(event.reload).to have_attributes(status: 'failed', retryable: true)
  end

  it 'does not try again after a 4xx' do
    stub_request(:post, url).to_return(status: 400, body: { error: { message: 'Invalid parameter', code: 100 } }.to_json)

    expect { described_class.perform_now(event.id) }.not_to have_enqueued_job(described_class)
    expect(event.reload).to have_attributes(status: 'failed', retryable: false, error_message: 'Invalid parameter')
  end

  it 'waits about one hour over its 6 attempts' do
    expect(described_class::WAITS.size + 1).to eq(6)
    expect(described_class::WAITS.sum).to eq(61.minutes)
  end

  it 'ignores a deleted event' do
    expect { described_class.perform_now(0) }.not_to raise_error
  end

  it 'does not log the arguments' do
    expect(described_class.log_arguments).to be(false)
  end
end
