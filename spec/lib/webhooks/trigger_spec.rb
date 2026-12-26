require 'rails_helper'

describe Webhooks::Trigger do
  include ActiveJob::TestHelper

  subject(:trigger) { described_class }

  let!(:account) { create(:account) }
  let!(:inbox) { create(:inbox, account: account) }
  let!(:conversation) { create(:conversation, inbox: inbox) }
  let!(:message) { create(:message, account: account, inbox: inbox, conversation: conversation) }

  let(:webhook_type) { :api_inbox_webhook }
  let(:url) { 'https://test.com' }
  let(:payload) { { hello: :hello } }
  let(:fetch_result) { instance_double(SafeFetch::Result) }
  let(:agent_bot_error_content) { I18n.t('conversations.activity.agent_bot.error_moved_to_open') }
  let(:default_timeout) { 5 }
  let(:webhook_timeout) { default_timeout }
  let(:base_headers) { { 'Content-Type' => 'application/json', 'Accept' => 'application/json' } }

  before do
    ActiveJob::Base.queue_adapter = :test
    allow(GlobalConfig).to receive(:get_value).and_call_original
    allow(GlobalConfig).to receive(:get_value).with('WEBHOOK_TIMEOUT').and_return(webhook_timeout)
    allow(GlobalConfig).to receive(:get_value).with('DEPLOYMENT_ENV').and_return(nil)
  end

  after do
    clear_enqueued_jobs
    clear_performed_jobs
  end

  describe '#execute' do
    it 'triggers webhook' do
      expect(SafeFetch).to receive(:fetch).with(
        url,
        method: :post,
        body: payload.to_json,
        headers: base_headers,
        open_timeout: webhook_timeout,
        read_timeout: webhook_timeout,
        validate_content_type: false
      ).and_yield(fetch_result)

      trigger.execute(url, payload, webhook_type)
    end

    it 'updates message status if webhook fails for message-created event' do
      payload = { event: 'message_created', conversation: { id: conversation.id }, id: message.id }

      expect(SafeFetch).to receive(:fetch).and_raise(SafeFetch::HttpError.new('500 Internal Server Error'))

      expect { trigger.execute(url, payload, webhook_type) }.to change { message.reload.status }.from('sent').to('failed')
    end

    it 'updates message status if webhook fails for message-updated event' do
      payload = { event: 'message_updated', conversation: { id: conversation.id }, id: message.id }

      expect(SafeFetch).to receive(:fetch).and_raise(SafeFetch::HttpError.new('500 Internal Server Error'))

      expect { trigger.execute(url, payload, webhook_type) }.to change { message.reload.status }.from('sent').to('failed')
    end

    it 'treats blocked private webhook URLs as failures' do
      payload = { event: 'message_created', conversation: { id: conversation.id }, id: message.id }

      expect { trigger.execute('http://127.0.0.1/webhook', payload, webhook_type) }
        .to change { message.reload.status }.from('sent').to('failed')
    end

    context 'when webhook type is agent bot' do
      let(:webhook_type) { :agent_bot_webhook }
      # Without a bot there, the message of the customer would open the pending conversation.
      let!(:pending_conversation) do
        create(:agent_bot_inbox, inbox: inbox)
        create(:conversation, inbox: inbox, status: :pending, account: account)
      end
      let!(:pending_message) { create(:message, account: account, inbox: inbox, conversation: pending_conversation) }

      it 'raises 500 errors for retry and does not reopen conversation immediately' do
        payload = { event: 'message_created', id: pending_message.id }

        expect(SafeFetch).to receive(:fetch).and_raise(SafeFetch::HttpError.new('500 Internal Server Error'))

        expect { trigger.execute(url, payload, webhook_type) }
          .to(raise_error do |error|
            expect(error.class.name).to eq('Webhooks::Trigger::RetryableError')
            expect(error.status).to eq(500)
          end)
        expect(pending_conversation.reload.status).to eq('pending')
        expect(Conversations::ActivityMessageJob).not_to have_been_enqueued
      end

      it 'raises 429 errors for retry and does not reopen conversation immediately' do
        payload = { event: 'message_created', id: pending_message.id }

        expect(SafeFetch).to receive(:fetch).and_raise(SafeFetch::HttpError.new('429 Too Many Requests'))

        expect { trigger.execute(url, payload, webhook_type) }
          .to(raise_error do |error|
            expect(error.class.name).to eq('Webhooks::Trigger::RetryableError')
            expect(error.status).to eq(429)
          end)
        expect(pending_conversation.reload.status).to eq('pending')
        expect(Conversations::ActivityMessageJob).not_to have_been_enqueued
      end

      it 'reopens conversation and enqueues activity message if pending' do
        payload = { event: 'message_created', id: pending_message.id }

        expect(SafeFetch).to receive(:fetch).and_raise(SafeFetch::HttpError.new('404 Not Found'))

        expect do
          perform_enqueued_jobs(only: Conversations::ActivityMessageJob) do
            trigger.execute(url, payload, webhook_type)
          end
        end.not_to(change { pending_message.reload.status })

        expect(pending_conversation.reload.status).to eq('open')

        activity_message = pending_conversation.reload.messages.order(:created_at).last
        expect(activity_message.message_type).to eq('activity')
        expect(activity_message.content).to eq(agent_bot_error_content)
      end

      it 'does not change message status or enqueue activity when conversation is not pending' do
        payload = { event: 'message_created', conversation: { id: conversation.id }, id: message.id }

        expect(SafeFetch).to receive(:fetch).and_raise(SafeFetch::HttpError.new('404 Not Found'))

        expect do
          trigger.execute(url, payload, webhook_type)
        end.not_to(change { message.reload.status })

        expect(Conversations::ActivityMessageJob).not_to have_been_enqueued
        expect(conversation.reload.status).to eq('open')
      end

      it 'keeps conversation pending when keep_pending_on_bot_failure setting is enabled' do
        account.update(keep_pending_on_bot_failure: true)
        payload = { event: 'message_created', id: pending_message.id }

        expect(SafeFetch).to receive(:fetch).and_raise(SafeFetch::HttpError.new('404 Not Found'))

        trigger.execute(url, payload, webhook_type)

        expect(Conversations::ActivityMessageJob).not_to have_been_enqueued
        expect(pending_conversation.reload.status).to eq('pending')
      end

      it 'reopens conversation when keep_pending_on_bot_failure setting is disabled' do
        account.update(keep_pending_on_bot_failure: false)
        payload = { event: 'message_created', id: pending_message.id }

        expect(SafeFetch).to receive(:fetch).and_raise(SafeFetch::HttpError.new('404 Not Found'))

        expect do
          perform_enqueued_jobs(only: Conversations::ActivityMessageJob) do
            trigger.execute(url, payload, webhook_type)
          end
        end.not_to(change { pending_message.reload.status })

        expect(pending_conversation.reload.status).to eq('open')

        activity_message = pending_conversation.reload.messages.order(:created_at).last
        expect(activity_message.message_type).to eq('activity')
        expect(activity_message.content).to eq(agent_bot_error_content)
      end
    end

    it 'handles 500 without raising for non-agent webhooks' do
      payload = { event: 'message_created', conversation: { id: conversation.id }, id: message.id }

      expect(SafeFetch).to receive(:fetch).and_raise(SafeFetch::HttpError.new('500 Internal Server Error'))

      expect { trigger.execute(url, payload, webhook_type) }.not_to raise_error
      expect(message.reload.status).to eq('failed')
    end
  end

  describe 'outbound audit' do
    let(:audit_url) { 'https://hooks.example.com/fixture-path?token=fixture-token' }
    let(:answer) { SafeFetch::Result.new(tempfile: nil, filename: nil, content_type: nil, status: 204) }

    it 'records a delivered webhook with the answer, the request sent and the token filtered' do
      allow(SafeFetch).to receive(:fetch).and_yield(answer)
      payload = { event: 'message_created', account: { id: account.id }, content: 'fixture-content' }

      trigger.execute(audit_url, payload, :account_webhook, delivery_id: 'fixture-delivery')

      delivery = OutboundWebhookDelivery.sole
      expect(delivery).to have_attributes(delivery_id: 'fixture-delivery', kind: 'account_webhook', event: 'message_created',
                                          account_id: account.id, host: 'hooks.example.com', state: 'delivered',
                                          http_status: 204, attempts: 1)
      expect(delivery.request_data['url']).to eq('https://hooks.example.com/fixture-path?token=[FILTRADO]')
      expect(delivery.request_data.dig('body', 'text')).to include('fixture-content')
      expect(delivery.attempts_data.sole).to include('state' => 'delivered', 'http_status' => 204)
      expect(delivery.attributes.to_s).not_to include('fixture-token')
    end

    it 'records a failed macro webhook with its HTTP code and error class' do
      allow(SafeFetch).to receive(:fetch).and_raise(SafeFetch::HttpError.new('404 Not Found'))

      trigger.execute(audit_url, { event: 'macro.executed', account: { id: account.id } }, :account_webhook)

      expect(OutboundWebhookDelivery.sole).to have_attributes(kind: 'macro_webhook', state: 'failed', http_status: 404,
                                                              error_type: 'SafeFetch::HttpError')
    end

    it 'counts the retries of an agent bot delivery on the same row' do
      allow(SafeFetch).to receive(:fetch).and_raise(SafeFetch::HttpError.new('500 Internal Server Error'))

      2.times do
        expect { trigger.execute(audit_url, payload, :agent_bot_webhook, delivery_id: 'bot-delivery') }
          .to raise_error(Webhooks::Trigger::RetryableError)
      end

      expect(OutboundWebhookDelivery.sole).to have_attributes(kind: 'agent_bot_webhook', state: 'retrying', attempts: 2,
                                                              http_status: 500)
    end

    it 'keeps sending when the audit cannot be written' do
      allow(OutboundWebhookDelivery).to receive(:upsert).and_raise(ActiveRecord::StatementInvalid, 'fixture failure')
      expect(SafeFetch).to receive(:fetch).and_yield(answer)

      expect { trigger.execute(audit_url, payload, :account_webhook) }.not_to raise_error
    end
  end

  describe 'request headers' do
    let(:payload) { { event: 'message_created' } }
    let(:body) { payload.to_json }

    context 'without secret or delivery_id' do
      it 'sends only content-type and accept headers' do
        expect(SafeFetch).to receive(:fetch).with(
          url,
          method: :post,
          body: body,
          headers: base_headers,
          open_timeout: webhook_timeout,
          read_timeout: webhook_timeout,
          validate_content_type: false
        ).and_yield(fetch_result)

        trigger.execute(url, payload, webhook_type)
      end
    end

    context 'with delivery_id' do
      it 'adds X-Chatwoot-Delivery header' do
        expect(SafeFetch).to receive(:fetch) do |received_url, **options, &block|
          expect(received_url).to eq(url)
          expect(options[:headers]['X-Chatwoot-Delivery']).to eq('test-uuid')
          expect(options[:headers]).not_to have_key('X-Chatwoot-Signature')
          expect(options[:headers]).not_to have_key('X-Chatwoot-Timestamp')
          block.call(fetch_result)
        end

        trigger.execute(url, payload, webhook_type, delivery_id: 'test-uuid')
      end
    end

    context 'with secret' do
      let(:secret) { 'test-secret' }

      it 'adds X-Chatwoot-Timestamp header' do
        expect(SafeFetch).to receive(:fetch) do |_received_url, **options, &block|
          expect(options[:headers]['X-Chatwoot-Timestamp']).to match(/\A\d+\z/)
          block.call(fetch_result)
        end

        trigger.execute(url, payload, webhook_type, secret: secret)
      end

      it 'adds X-Chatwoot-Signature header with correct HMAC' do
        expect(SafeFetch).to receive(:fetch) do |_received_url, **options, &block|
          ts = options[:headers]['X-Chatwoot-Timestamp']
          expected_sig = "sha256=#{OpenSSL::HMAC.hexdigest('SHA256', secret, "#{ts}.#{body}")}"
          expect(options[:headers]['X-Chatwoot-Signature']).to eq(expected_sig)
          block.call(fetch_result)
        end

        trigger.execute(url, payload, webhook_type, secret: secret)
      end

      it 'signs timestamp.body not just body' do
        expect(SafeFetch).to receive(:fetch) do |_received_url, **options, &block|
          wrong_sig = "sha256=#{OpenSSL::HMAC.hexdigest('SHA256', secret, body)}"
          expect(options[:headers]['X-Chatwoot-Signature']).not_to eq(wrong_sig)
          block.call(fetch_result)
        end

        trigger.execute(url, payload, webhook_type, secret: secret)
      end
    end

    context 'with both secret and delivery_id' do
      it 'includes all three security headers' do
        expect(SafeFetch).to receive(:fetch) do |_received_url, **options, &block|
          expect(options[:headers]['X-Chatwoot-Delivery']).to eq('abc-123')
          expect(options[:headers]['X-Chatwoot-Timestamp']).to be_present
          expect(options[:headers]['X-Chatwoot-Signature']).to start_with('sha256=')
          block.call(fetch_result)
        end

        trigger.execute(url, payload, webhook_type, secret: 'mysecret', delivery_id: 'abc-123')
      end
    end
  end

  it 'does not update message status if webhook fails for other events' do
    payload = { event: 'conversation_created', conversation: { id: conversation.id }, id: message.id }

    expect(SafeFetch).to receive(:fetch).and_raise(SafeFetch::HttpError.new('500 Internal Server Error'))

    expect { trigger.execute(url, payload, webhook_type) }.not_to(change { message.reload.status })
  end

  context 'when webhook timeout configuration is blank' do
    let(:webhook_timeout) { nil }

    it 'falls back to default timeout' do
      expect(SafeFetch).to receive(:fetch).with(
        url,
        method: :post,
        body: payload.to_json,
        headers: base_headers,
        open_timeout: default_timeout,
        read_timeout: default_timeout,
        validate_content_type: false
      ).and_yield(fetch_result)

      trigger.execute(url, payload, webhook_type)
    end
  end

  context 'when webhook timeout configuration is invalid' do
    let(:webhook_timeout) { -1 }

    it 'falls back to default timeout' do
      expect(SafeFetch).to receive(:fetch).with(
        url,
        method: :post,
        body: payload.to_json,
        headers: base_headers,
        open_timeout: default_timeout,
        read_timeout: default_timeout,
        validate_content_type: false
      ).and_yield(fetch_result)

      trigger.execute(url, payload, webhook_type)
    end
  end
end
