require 'rails_helper'

# The per-number URL now serves only 360dialog inboxes; WhatsApp Cloud numbers use /webhooks/whatsapp.
RSpec.describe 'Webhooks::WhatsappController', type: :request do
  let(:cloud_channel) do
    create(:channel_whatsapp, provider: 'whatsapp_cloud', phone_number: '+5521000000101',
                              sync_templates: false, validate_provider_config: false)
  end
  let(:dialog_channel) { create(:channel_whatsapp, provider: 'default', sync_templates: false, validate_provider_config: false) }
  let(:client_secret) { 'fake-whatsapp-app-secret' }
  let(:body) { { content: 'hello' }.to_json }

  def post_webhook(path, body, headers: {})
    with_modified_env(WHATSAPP_APP_SECRET: client_secret) do
      post path, params: body, headers: { 'CONTENT_TYPE' => 'application/json' }.merge(headers)
    end
  end

  def signed_headers(body)
    { 'X-Hub-Signature-256' => "sha256=#{OpenSSL::HMAC.hexdigest('SHA256', client_secret, body)}" }
  end

  before do
    allow(Webhooks::WhatsappEventsJob).to receive(:perform_later)
    InstallationConfig.where(name: %w[WHATSAPP_APP_SECRET WHATSAPP_WEBHOOK_VERIFY_TOKEN]).delete_all
    create(:installation_config, name: 'WHATSAPP_WEBHOOK_VERIFY_TOKEN', value: 'fake-global-verify-token-0001', locked: false)
    GlobalConfig.clear_cache
  end

  describe 'GET /webhooks/whatsapp/:phone_number' do
    it 'answers 410 Gone even with the Super Admin token' do
      get "/webhooks/whatsapp/#{cloud_channel.phone_number}",
          params: { 'hub.challenge' => '123456', 'hub.mode' => 'subscribe', 'hub.verify_token' => 'fake-global-verify-token-0001' }

      expect(response).to have_http_status(:gone)
      expect(response.body).not_to include('123456')
    end

    it 'answers 410 Gone with an old inbox token' do
      cloud_channel.update_column(:provider_config, cloud_channel.provider_config.merge('webhook_verify_token' => 'fake-inbox-token')) # rubocop:disable Rails/SkipsModelValidations

      get "/webhooks/whatsapp/#{cloud_channel.phone_number}", params: { 'hub.challenge' => '123456', 'hub.verify_token' => 'fake-inbox-token' }

      expect(response).to have_http_status(:gone)
    end

    it 'logs one line without the number or the token' do
      allow(Rails.logger).to receive(:info)

      get '/webhooks/whatsapp/+5521000000199', params: { 'hub.challenge' => '1', 'hub.verify_token' => 'fake-wrong-token' }

      expect(Rails.logger).to have_received(:info).with('[WHATSAPP_PER_NUMBER_WEBHOOK] verification refused with 410: use /webhooks/whatsapp')
    end
  end

  describe 'POST /webhooks/whatsapp/:phone_number' do
    let(:cloud_body) do
      { object: 'whatsapp_business_account',
        entry: [{ changes: [{ field: 'messages',
                              value: { metadata: { display_phone_number: cloud_channel.phone_number.delete_prefix('+'),
                                                   phone_number_id: cloud_channel.provider_config['phone_number_id'] } } }] }] }.to_json
    end

    it 'answers 410 Gone for a signed event of a WhatsApp Cloud number' do
      post_webhook("/webhooks/whatsapp/#{cloud_channel.phone_number}", cloud_body, headers: signed_headers(cloud_body))

      expect(response).to have_http_status(:gone)
      expect(Webhooks::WhatsappEventsJob).not_to have_received(:perform_later)
    end

    it 'answers 410 Gone for an unknown number' do
      post_webhook('/webhooks/whatsapp/+5521000000199', body, headers: signed_headers(body))

      expect(response).to have_http_status(:gone)
      expect(Webhooks::WhatsappEventsJob).not_to have_received(:perform_later)
    end

    it 'logs one line without the number or the payload' do
      allow(Rails.logger).to receive(:info)

      post_webhook("/webhooks/whatsapp/#{cloud_channel.phone_number}", cloud_body, headers: signed_headers(cloud_body))

      expect(Rails.logger).to have_received(:info).with('[WHATSAPP_PER_NUMBER_WEBHOOK] event refused with 410: use /webhooks/whatsapp')
    end

    it 'does not resolve the channel from the query string' do
      dialog_channel.update_column(:provider_config, dialog_channel.provider_config.except('webhook_token')) # rubocop:disable Rails/SkipsModelValidations
      metadata = { display_phone_number: dialog_channel.phone_number.delete_prefix('+'),
                   phone_number_id: dialog_channel.provider_config['phone_number_id'] }
      query = Rack::Utils.build_nested_query(entry: [{ changes: [{ value: { metadata: metadata } }] }])

      post_webhook("/webhooks/whatsapp/123221321?#{query}", { object: 'whatsapp_business_account' }.to_json)

      expect(response).to have_http_status(:gone)
      expect(Webhooks::WhatsappEventsJob).not_to have_received(:perform_later)
    end

    context 'with 360dialog channels' do
      let(:webhook_token) { dialog_channel.provider_config['webhook_token'] }

      it 'accepts webhooks with the channel webhook token' do
        post_webhook("/webhooks/whatsapp/#{dialog_channel.phone_number}?webhook_token=#{webhook_token}", body)

        expect(response).to have_http_status(:success)
        expect(Webhooks::WhatsappEventsJob).to have_received(:perform_later).with(hash_excluding('webhook_token'))
      end

      it 'rejects webhooks without the webhook token' do
        post_webhook("/webhooks/whatsapp/#{dialog_channel.phone_number}", body)

        expect(response).to have_http_status(:unauthorized)
        expect(Webhooks::WhatsappEventsJob).not_to have_received(:perform_later)
      end

      it 'rejects webhooks with an invalid webhook token' do
        post_webhook("/webhooks/whatsapp/#{dialog_channel.phone_number}?webhook_token=invalid", body)

        expect(response).to have_http_status(:unauthorized)
        expect(Webhooks::WhatsappEventsJob).not_to have_received(:perform_later)
      end

      it 'accepts webhooks for channels that do not have a webhook token yet' do
        dialog_channel.update_column(:provider_config, dialog_channel.provider_config.except('webhook_token')) # rubocop:disable Rails/SkipsModelValidations

        post_webhook("/webhooks/whatsapp/#{dialog_channel.phone_number}", body)

        expect(response).to have_http_status(:success)
        expect(Webhooks::WhatsappEventsJob).to have_received(:perform_later)
      end

      it 'acknowledges tracking-only payloads without enqueueing a job' do
        tracking = { object: 'whatsapp_business_account',
                     entry: [{ changes: [{ field: 'tracking_events', value: { events: [{ event_name: 'delivered' }] } }] }] }.to_json

        post_webhook("/webhooks/whatsapp/#{dialog_channel.phone_number}?webhook_token=#{webhook_token}", tracking)

        expect(response).to have_http_status(:ok)
        expect(Webhooks::WhatsappEventsJob).not_to have_received(:perform_later)
      end

      it 'rejects events for a number in the inactive list' do
        allow(GlobalConfig).to receive(:get_value).and_call_original
        allow(GlobalConfig).to receive(:get_value).with('INACTIVE_WHATSAPP_NUMBERS').and_return(dialog_channel.phone_number)

        post_webhook("/webhooks/whatsapp/#{dialog_channel.phone_number}?webhook_token=#{webhook_token}", body)

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body['error']).to eq('Inactive WhatsApp number')
      end
    end
  end
end
