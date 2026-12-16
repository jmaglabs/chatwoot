require 'rails_helper'

describe Webhooks::OpenbotDelivery do
  let(:account) { create(:account) }
  let(:secret) { 'openbot-signing-secret-0123456789' }
  let(:webhook) do
    create(:webhook, account: account, url: 'https://signal.example.com/v1/webhooks/abc', payload_format: :openbot, signing_secret: secret)
  end
  let(:payload) { { event: 'message_created', id: 42, content: 'Olá', conversation: { id: 7, display_id: 3 } } }
  let(:delivery_id) { '6c1f8a0e-2b9d-4c55-9a51-2f0f1f7a9d10' }
  let(:occurred_at) { '2026-12-16T02:30:00.000Z' }
  let(:delivery) { described_class.new(webhook, payload, delivery_id: delivery_id, occurred_at: occurred_at) }
  let(:fetch_result) { instance_double(SafeFetch::Result) }

  before do
    allow(GlobalConfig).to receive(:get_value).and_call_original
    allow(GlobalConfig).to receive(:get_value).with('WEBHOOK_TIMEOUT').and_return(nil)
  end

  describe '#perform' do
    it 'posts the OpenBot envelope with a signature OpenBot can check' do
      sent = {}
      allow(SafeFetch).to receive(:fetch) do |url, **options, &block|
        sent = options.merge(url: url)
        block.call(fetch_result)
      end

      travel_to(Time.zone.at(1_797_388_200)) { delivery.perform }

      body = JSON.parse(sent[:body])
      headers = sent[:headers]
      expected_signature = OpenSSL::HMAC.hexdigest('SHA256', secret, "1797388200.#{delivery_id}.#{sent[:body]}")

      expect(sent[:url]).to eq(webhook.url)
      expect(sent).to include(method: :post, open_timeout: 5, read_timeout: 5, validate_content_type: false)
      expect(body).to eq('type' => 'message_created', 'occurredAt' => occurred_at,
                         'data' => { 'event' => 'message_created', 'id' => 42, 'content' => 'Olá',
                                     'conversation' => { 'id' => 7, 'display_id' => 3 } })
      expect(headers).to include('Content-Type' => 'application/json', 'x-openbot-timestamp' => '1797388200',
                                 'x-openbot-delivery-id' => delivery_id, 'x-openbot-signature' => "sha256=#{expected_signature}")
      expect(headers.keys.grep(/chatwoot/i)).to be_empty
    end

    it 'asks for a retry when OpenBot answers 503' do
      allow(SafeFetch).to receive(:fetch).and_raise(SafeFetch::HttpError.new('503 Service Unavailable'))

      expect { delivery.perform }.to raise_error(described_class::RetryableError)
    end

    it 'asks for a retry on a network timeout' do
      allow(SafeFetch).to receive(:fetch).and_raise(SafeFetch::FetchError.new('execution expired'))

      expect { delivery.perform }.to raise_error(described_class::RetryableError)
    end

    it 'does not retry a rejected signature and logs without the secret' do
      allow(SafeFetch).to receive(:fetch).and_raise(SafeFetch::HttpError.new('401 Unauthorized'))
      allow(Rails.logger).to receive(:warn)

      expect { delivery.perform }.not_to raise_error
      expect(Rails.logger).to have_received(:warn)
        .with(a_string_including('401 Unauthorized').and(satisfy { |message| message.exclude?(secret) }))
    end

    it 'does not retry an unsafe URL' do
      allow(SafeFetch).to receive(:fetch).and_raise(SafeFetch::UnsafeUrlError.new('blocked'))

      expect { delivery.perform }.not_to raise_error
    end
  end

  describe 'outbound audit' do
    it 'records the delivery with the OpenBot answer and the body sent, without the signature or secret' do
      allow(SafeFetch).to receive(:fetch)
        .and_yield(SafeFetch::Result.new(tempfile: nil, filename: nil, content_type: nil, status: 202))

      delivery.perform

      audit = OutboundWebhookDelivery.sole
      expect(audit).to have_attributes(delivery_id: delivery_id, kind: 'openbot_webhook', event: 'message_created',
                                       account_id: account.id, host: 'signal.example.com', state: 'delivered',
                                       http_status: 202, attempts: 1)
      expect(audit.request_data['headers']).to include('x-openbot-signature' => '[FILTRADO]')
      expect(audit.request_data.dig('body', 'text')).to include('Olá')
      expect(audit.attributes.to_s).not_to include(secret)
    end

    it 'keeps a retry and the final answer of the same delivery on one row' do
      allow(SafeFetch).to receive(:fetch).and_raise(SafeFetch::HttpError.new('503 Service Unavailable'))
      expect { delivery.perform }.to raise_error(described_class::RetryableError)
      expect(OutboundWebhookDelivery.sole).to have_attributes(state: 'retrying', http_status: 503, attempts: 1)

      allow(SafeFetch).to receive(:fetch).and_raise(SafeFetch::HttpError.new('401 Unauthorized'))
      delivery.perform

      expect(OutboundWebhookDelivery.sole).to have_attributes(state: 'failed', http_status: 401, attempts: 2,
                                                              error_type: 'SafeFetch::HttpError')
    end
  end

  describe '#request_body' do
    it 'keeps the body under the OpenBot size limit by dropping e-mail bodies first' do
      big_payload = payload.merge(content: 'a' * 30_000, content_attributes: { email: { html_content: { full: 'b' * 600_000 } } })
      body = described_class.new(webhook, big_payload, delivery_id: delivery_id, occurred_at: occurred_at).request_body
      data = JSON.parse(body)['data']

      expect(body.bytesize).to be <= described_class::MAX_BODY_BYTES
      expect(data).not_to have_key('content_attributes')
      expect(data['content'].length).to eq(described_class::MAX_TEXT_LENGTH)
      expect(data['truncated']).to be true
    end

    it 'falls back to identifiers when the trimmed body is still too big' do
      many_items = Array.new(60) { |index| { id: index, content: 'c' * 15_000 } }
      body = described_class.new(webhook, payload.merge(items: many_items), delivery_id: delivery_id, occurred_at: occurred_at).request_body
      data = JSON.parse(body)['data']

      expect(body.bytesize).to be <= described_class::MAX_BODY_BYTES
      expect(data).to include('event' => 'message_created', 'id' => 42, 'truncated' => true,
                              'conversation' => { 'id' => 7, 'display_id' => 3 })
      expect(data).not_to have_key('items')
    end
  end
end
