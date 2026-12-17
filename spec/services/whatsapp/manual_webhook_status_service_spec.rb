require 'rails_helper'

RSpec.describe Whatsapp::ManualWebhookStatusService do
  let(:channel) do
    create(:channel_whatsapp, provider: 'whatsapp_cloud', phone_number: '+5521000000001',
                              sync_templates: false, validate_provider_config: false)
  end
  let(:api_client) { instance_double(Whatsapp::FacebookApiClient) }

  def status_with(configured_url)
    allow(Whatsapp::FacebookApiClient).to receive(:new).and_return(api_client)
    allow(api_client).to receive(:fetch_phone_number)
      .and_return({ 'webhook_configuration' => { 'application' => configured_url } })
    allow(api_client).to receive(:fetch_subscribed_apps).and_return({ 'data' => [{ 'id' => 'app' }] })

    with_modified_env FRONTEND_URL: 'https://chat.example.test' do
      described_class.new(channel).perform
    end
  end

  it 'shows the single callback URL' do
    expect(status_with('https://chat.example.test/webhooks/whatsapp'))
      .to include(callback_url: 'https://chat.example.test/webhooks/whatsapp', callback_configured: true)
  end

  it 'flags the old per-number URL, which now answers 410' do
    expect(status_with('https://chat.example.test/webhooks/whatsapp/+5521000000001')).to include(callback_configured: false)
  end

  it 'flags another URL' do
    expect(status_with('https://other.example.test/hook')).to include(callback_configured: false)
  end
end
