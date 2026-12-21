require 'rails_helper'

RSpec.describe Webhooks::WhatsappQrEventsJob do
  include_context 'with whatsapp qr providers'

  let!(:channel) { create_qr_channel(provider: 'zapi') }
  let(:payload) do
    { 'type' => 'ReceivedCallback', 'messageId' => 'JOB1', 'phone' => '5511977776666', 'senderName' => 'Cliente Teste',
      'text' => { 'message' => 'Oi' } }
  end

  it 'processes the event of a QR provider inbox' do
    expect { described_class.perform_now(channel.id, payload) }.to change(channel.inbox.messages, :count).by(1)
  end

  it 'waits a little before processing a message typed on the linked phone' do
    own = payload.merge('fromMe' => true)

    expect { described_class.perform_now(channel.id, own) }.to have_enqueued_job(described_class).with(channel.id, own, true)
    expect(channel.inbox.messages.count).to eq(0)

    expect { described_class.perform_now(channel.id, own, true) }.to change(channel.inbox.messages, :count).by(1)
  end

  it 'processes without the lock when the lock stays busy' do
    expect { described_class.new.process_without_lock(channel.id, payload) }.to change(channel.inbox.messages, :count).by(1)
  end

  it 'skips suspended accounts' do
    channel.account.update!(status: :suspended)

    expect { described_class.perform_now(channel.id, payload) }.not_to change(Message, :count)
  end

  it 'skips channels that are not QR providers' do
    other = create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)

    expect(Whatsapp::Qr::IncomingEventService).not_to receive(:new)
    described_class.perform_now(other.id, payload)
  end
end
