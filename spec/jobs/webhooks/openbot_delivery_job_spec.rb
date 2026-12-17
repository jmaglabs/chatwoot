require 'rails_helper'

RSpec.describe Webhooks::OpenbotDeliveryJob do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:webhook) { create(:webhook, account: account, payload_format: :openbot, signing_secret: 'openbot-signing-secret-0123456789') }
  let(:payload) { { event: 'conversation_created', id: 1 } }
  let(:delivery) { instance_double(Webhooks::OpenbotDelivery, perform: nil) }

  it 'is queued on the medium queue' do
    expect { described_class.perform_later(webhook.id, payload, 'delivery-1', '2026-12-16T02:30:00.000Z') }
      .to have_enqueued_job(described_class).on_queue('medium')
  end

  it 'sends with the secret read at send time' do
    allow(Webhooks::OpenbotDelivery).to receive(:new).and_return(delivery)

    described_class.perform_now(webhook.id, payload, 'delivery-1', '2026-12-16T02:30:00.000Z')

    expect(Webhooks::OpenbotDelivery).to have_received(:new)
      .with(webhook, payload, delivery_id: 'delivery-1', occurred_at: '2026-12-16T02:30:00.000Z')
    expect(delivery).to have_received(:perform)
  end

  it 'skips a deleted webhook' do
    allow(Webhooks::OpenbotDelivery).to receive(:new)
    webhook_id = webhook.id
    webhook.destroy!

    described_class.perform_now(webhook_id, payload, 'delivery-1', '2026-12-16T02:30:00.000Z')

    expect(Webhooks::OpenbotDelivery).not_to have_received(:new)
  end

  it 'sends a Chatwoot webhook with a pasted secret' do
    signed = create(:webhook, account: account, url: 'https://receiver.example.com/hooks',
                              signing_secret: 'receiver-signing-secret-0123456789')
    allow(Webhooks::OpenbotDelivery).to receive(:new).and_return(delivery)

    described_class.perform_now(signed.id, payload, 'delivery-1', '2026-12-16T02:30:00.000Z')

    expect(Webhooks::OpenbotDelivery).to have_received(:new)
      .with(signed, payload, delivery_id: 'delivery-1', occurred_at: '2026-12-16T02:30:00.000Z')
  end

  it 'skips a webhook whose pasted secret was removed' do
    allow(Webhooks::OpenbotDelivery).to receive(:new)
    webhook.update!(remove_signing_secret: true)

    described_class.perform_now(webhook.id, payload, 'delivery-1', '2026-12-16T02:30:00.000Z')

    expect(Webhooks::OpenbotDelivery).not_to have_received(:new)
  end

  it 'retries with the same delivery id when OpenBot asks for it' do
    allow(Webhooks::OpenbotDelivery).to receive(:new).and_return(delivery)
    allow(delivery).to receive(:perform).and_raise(Webhooks::OpenbotDelivery::RetryableError, '503 Service Unavailable')

    described_class.perform_now(webhook.id, payload, 'delivery-1', '2026-12-16T02:30:00.000Z')

    expect(described_class).to have_been_enqueued.with(webhook.id, payload, 'delivery-1', '2026-12-16T02:30:00.000Z')
  end

  it 'marks the audited delivery as failed when OpenBot keeps asking for a retry' do
    allow(SafeFetch).to receive(:fetch).and_raise(SafeFetch::HttpError.new('503 Service Unavailable'))
    allow(Rails.logger).to receive(:warn)

    perform_enqueued_jobs do
      described_class.perform_later(webhook.id, payload, 'delivery-1', '2026-12-16T02:30:00.000Z')
    end

    expect(OutboundWebhookDelivery.sole).to have_attributes(delivery_id: 'delivery-1', kind: 'openbot_webhook', state: 'failed',
                                                            attempts: 6, http_status: 503)
  end
end
