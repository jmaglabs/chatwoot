require 'rails_helper'

RSpec.describe Webhooks::WhatsappAccountEventsJob do
  let(:channel) { create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }

  def payload(field, value)
    { 'object' => 'whatsapp_business_account', 'entry' => [{ 'id' => 'waba-1', 'changes' => [{ 'field' => field, 'value' => value }] }] }
  end

  it 'sends the marketing choice and the account events to their own services', :aggregate_failures do
    marketing = instance_double(Whatsapp::MarketingPreferencesService, perform: true)
    processor = instance_double(Whatsapp::AccountEvents::Processor, perform: true)
    allow(Whatsapp::MarketingPreferencesService).to receive(:new).with(channel: channel, value: { 'a' => 1 }).and_return(marketing)
    allow(Whatsapp::AccountEvents::Processor).to receive(:new).and_return(processor)

    described_class.perform_now(channel.id, payload('user_preferences', { 'a' => 1 }))
    expect(processor).not_to have_received(:perform)
    described_class.perform_now(channel.id, payload('account_update', { 'event' => 'X' }))

    expect(marketing).to have_received(:perform).once
    expect(processor).to have_received(:perform).once
  end

  it 'does nothing for a removed inbox or a suspended account' do
    allow(Whatsapp::AccountEvents::Processor).to receive(:new)
    described_class.perform_now(0, payload('account_update', {}))
    channel.account.suspended!
    described_class.perform_now(channel.id, payload('account_update', {}))

    expect(Whatsapp::AccountEvents::Processor).not_to have_received(:new)
  end
end
