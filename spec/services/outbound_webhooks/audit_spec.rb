require 'rails_helper'

RSpec.describe OutboundWebhooks::Audit do
  let(:url) { 'https://hooks.example.com/routine/fixture-token?key=fixture-key' }
  let(:payload) { { event: 'message_created', account: { id: 42, name: 'Fixture' }, content: 'fixture-content' } }
  let(:audit) { described_class.new(kind: :account_webhook, url: url, payload: payload, delivery_id: 'fixture-delivery') }

  describe '#attempt' do
    it 'stores the outcome without the payload or the URL path' do
      audit.attempt(:delivered, started_at: Process.clock_gettime(Process::CLOCK_MONOTONIC), http_status: 200)

      delivery = OutboundWebhookDelivery.sole
      expect(delivery).to have_attributes(delivery_id: 'fixture-delivery', kind: 'account_webhook', event: 'message_created',
                                          account_id: 42, host: 'hooks.example.com', state: 'delivered', http_status: 200,
                                          attempts: 1, error_type: nil)
      expect(delivery.duration_ms).to be >= 0
      expect(delivery.attributes.to_s).not_to include('fixture-token', 'fixture-key', 'fixture-content', 'Fixture')
    end

    it 'updates the same row on each attempt of a delivery' do
      audit.attempt(:retrying, error: SafeFetch::HttpError.new('500 Internal Server Error'))
      expect(OutboundWebhookDelivery.sole).to have_attributes(state: 'retrying', http_status: 500, attempts: 1,
                                                              error_type: 'SafeFetch::HttpError')

      described_class.new(kind: :account_webhook, url: url, payload: payload, delivery_id: 'fixture-delivery')
                     .attempt(:delivered, http_status: 200)
      expect(OutboundWebhookDelivery.sole).to have_attributes(state: 'delivered', http_status: 200, attempts: 2, error_type: nil)
    end

    it 'gives a delivery without an id its own row and keeps only the error class' do
      macro_audit = described_class.new(kind: :macro_webhook, url: url, payload: payload, delivery_id: nil)
      macro_audit.attempt(:failed, error: SafeFetch::UnsafeUrlError.new("blocked #{url}"))

      delivery = OutboundWebhookDelivery.sole
      expect(delivery).to have_attributes(state: 'failed', http_status: nil, error_type: 'SafeFetch::UnsafeUrlError')
      expect(delivery.delivery_id).to be_present
      expect(delivery.attributes.to_s).not_to include('fixture-token')
    end

    it 'finds the account of typing events and of the installation webhook' do
      described_class.new(kind: :account_webhook, url: url, delivery_id: 'typing',
                          payload: { event: 'conversation_typing_on', conversation: { account: { id: 7 } } })
                     .attempt(:delivered)
      described_class.new(kind: :installation_webhook, url: url, delivery_id: 'installation',
                          payload: { 'event' => 'account_created', 'id' => 9 })
                     .attempt(:delivered)

      expect(OutboundWebhookDelivery.order(:id).pluck(:delivery_id, :account_id)).to eq([['typing', 7], ['installation', 9]])
    end

    it 'never stops the delivery when the audit cannot be written' do
      allow(OutboundWebhookDelivery).to receive(:upsert).and_raise(ActiveRecord::StatementInvalid, 'fixture failure')
      allow(Rails.logger).to receive(:warn)

      expect { audit.attempt(:delivered, http_status: 200) }.not_to raise_error
      expect(Rails.logger).to have_received(:warn).with(a_string_including('ActiveRecord::StatementInvalid'))
    end
  end

  describe '.give_up' do
    it 'marks the delivery as failed and keeps the last answer' do
      audit.attempt(:retrying, error: SafeFetch::HttpError.new('503 Service Unavailable'))

      described_class.give_up('fixture-delivery')

      expect(OutboundWebhookDelivery.sole).to have_attributes(state: 'failed', http_status: 503, attempts: 1)
    end

    it 'ignores a blank delivery id' do
      audit.attempt(:retrying)

      described_class.give_up(nil)

      expect(OutboundWebhookDelivery.sole.state).to eq('retrying')
    end
  end

  describe '.kind_for' do
    it 'tells automations, macros and the installation webhook apart from account webhooks' do
      expect(described_class.kind_for(:account_webhook, { event: 'automation_event.conversation_created' })).to eq('automation_webhook')
      expect(described_class.kind_for(:account_webhook, { 'event' => 'macro.executed' })).to eq('macro_webhook')
      expect(described_class.kind_for(:account_webhook, { event: 'account_created' })).to eq('installation_webhook')
      expect(described_class.kind_for(:account_webhook, { event: 'message_created' })).to eq('account_webhook')
      expect(described_class.kind_for(:agent_bot_webhook, { event: 'message_created' })).to eq('agent_bot_webhook')
      expect(described_class.kind_for(:api_inbox_webhook, nil)).to eq('api_inbox_webhook')
    end
  end
end
