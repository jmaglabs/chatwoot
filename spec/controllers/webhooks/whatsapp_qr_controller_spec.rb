require 'rails_helper'

RSpec.describe 'Webhooks::WhatsappQrController', type: :request do
  include_context 'with whatsapp qr providers'

  def post_event(provider, token, body, headers = {})
    post "/webhooks/whatsapp_qr/#{provider}/#{token}", params: body.is_a?(String) ? body : body.to_json,
                                                       headers: { 'Content-Type' => 'application/json' }.merge(headers)
  end

  describe 'Evolution API' do
    let!(:channel) { create_qr_channel(provider: 'evolution') }
    let(:token) { channel.provider_config['webhook_token'] }
    let(:secret) { { 'X-Chatwoot-Webhook-Secret' => channel.provider_config['webhook_secret'] } }
    let(:event) do
      { event: 'messages.upsert', instance: channel.provider_config['instance'], apikey: 'fake-instance-key',
        data: { key: { id: 'MSG1', remoteJid: '5511977776666@s.whatsapp.net' }, message: { conversation: 'Oi' } } }
    end

    it 'queues an event with the secret header of the inbox, without the API key' do
      expect { post_event('evolution', token, event, secret) }.to have_enqueued_job(Webhooks::WhatsappQrEventsJob)
        .with(channel.id, hash_including('event' => 'messages.upsert', 'instance' => channel.provider_config['instance']))
      expect(response).to have_http_status(:ok)
      expect(ActiveJob::Base.queue_adapter.enqueued_jobs.last[:args].to_json).not_to include('fake-instance-key')
    end

    it 'rejects a wrong or missing secret header' do
      expect { post_event('evolution', token, event, 'X-Chatwoot-Webhook-Secret' => 'wrong') }.not_to have_enqueued_job
      expect(response).to have_http_status(:unauthorized)

      post_event('evolution', token, event)
      expect(response).to have_http_status(:unauthorized)
    end

    it 'returns not found for an unknown token or another provider path' do
      post_event('evolution', 'f' * 48, event, secret)
      expect(response).to have_http_status(:not_found)

      post_event('uazapi', token, event, secret)
      expect(response).to have_http_status(:not_found)

      post_event('evolution', 'short', event, secret)
      expect(response).to have_http_status(:not_found)
    end

    it 'rejects a body that is not a JSON object' do
      post_event('evolution', token, 'not json', secret)
      expect(response).to have_http_status(:bad_request)

      post_event('evolution', token, '[1,2]', secret)
      expect(response).to have_http_status(:bad_request)
    end
  end

  describe 'Uazapi' do
    let!(:channel) { create_qr_channel(provider: 'uazapi') }
    let(:token) { channel.provider_config['webhook_token'] }

    it 'checks the instance token in the body and does not queue it' do
      body = { EventType: 'messages', token: WhatsappQrSpecHelpers::UAZAPI_TEST_INSTANCE_TOKEN, message: { messageid: 'MSG1' } }

      expect { post_event('uazapi', token, body) }.to have_enqueued_job(Webhooks::WhatsappQrEventsJob)
        .with(channel.id, { 'EventType' => 'messages', 'message' => { 'messageid' => 'MSG1' } })

      post_event('uazapi', token, body.merge(token: 'other-token'))
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'Z-API' do
    let!(:channel) { create_qr_channel(provider: 'zapi') }
    let(:token) { channel.provider_config['webhook_token'] }

    it 'checks the instance ID' do
      body = { type: 'ReceivedCallback', instanceId: WhatsappQrSpecHelpers::ZAPI_TEST_INSTANCE, messageId: 'MSG1', phone: '5511977776666' }

      expect { post_event('zapi', token, body) }.to have_enqueued_job(Webhooks::WhatsappQrEventsJob)
      expect(response).to have_http_status(:ok)

      post_event('zapi', token, body.merge(instanceId: 'OTHERINSTANCE01'))
      expect(response).to have_http_status(:unauthorized)
    end
  end
end
