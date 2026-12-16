require 'rails_helper'

RSpec.describe Webhooks::WahaEventsJob do
  let(:channel) { create_waha_channel }
  let(:event) do
    { 'event' => 'message.any', 'session' => channel.provider_config['session'],
      'payload' => { 'id' => 'false_5511977776666@c.us_JOB1', 'from' => '5511977776666@c.us', 'body' => 'Oi' } }
  end

  it 'processes the event of a WAHA channel' do
    expect { described_class.perform_now(channel.id, event) }.to change(channel.inbox.messages, :count).by(1)
  end

  it 'skips suspended accounts' do
    channel.account.update!(status: :suspended)

    expect { described_class.perform_now(channel.id, event) }.not_to change(Message, :count)
  end

  it 'skips channels that are not WAHA' do
    other = create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)

    expect(Whatsapp::Waha::IncomingEventService).not_to receive(:new)
    described_class.perform_now(other.id, event)
  end
end
