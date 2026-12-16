require 'rails_helper'

RSpec.describe 'Webhooks::WahaController', type: :request do
  let(:channel) { create_waha_channel }
  let(:token) { channel.provider_config['webhook_token'] }
  let(:event) do
    { id: 'evt_1', event: 'message.any', session: channel.provider_config['session'],
      payload: { id: 'false_5511977776666@c.us_ABC', from: '5511977776666@c.us', body: 'Oi' } }
  end

  def post_event(body, signature: nil, webhook_token: token)
    signature ||= OpenSSL::HMAC.hexdigest('SHA512', channel.provider_config['hmac_key'], body)
    post "/webhooks/waha/#{webhook_token}", params: body, headers: { 'Content-Type' => 'application/json', 'X-Webhook-Hmac' => signature }
  end

  it 'queues an event signed with the inbox HMAC key' do
    body = event.to_json

    expect { post_event(body) }.to have_enqueued_job(Webhooks::WahaEventsJob)
      .with(channel.id, hash_including('event' => 'message.any', 'id' => 'evt_1'))
    expect(response).to have_http_status(:ok)
  end

  it 'rejects a wrong signature' do
    expect { post_event(event.to_json, signature: 'a' * 128) }.not_to have_enqueued_job(Webhooks::WahaEventsJob)
    expect(response).to have_http_status(:unauthorized)
  end

  it 'rejects a missing signature' do
    channel
    post "/webhooks/waha/#{token}", params: event.to_json, headers: { 'Content-Type' => 'application/json' }

    expect(response).to have_http_status(:unauthorized)
  end

  it 'returns not found for an unknown token' do
    channel
    post_event(event.to_json, webhook_token: 'f' * 48)

    expect(response).to have_http_status(:not_found)
  end

  it 'ignores events of another session' do
    body = event.merge(session: 'cw_other').to_json

    expect { post_event(body) }.not_to have_enqueued_job(Webhooks::WahaEventsJob)
    expect(response).to have_http_status(:ok)
  end

  it 'rejects a body that is not a JSON object' do
    post_event('[1,2]')

    expect(response).to have_http_status(:bad_request)
  end

  it 'keeps WAHA inboxes out of the unsigned WhatsApp webhook' do
    post "/webhooks/whatsapp/#{channel.phone_number}", params: { object: 'whatsapp_business_account' }

    expect(response).to have_http_status(:not_found)
  end
end
