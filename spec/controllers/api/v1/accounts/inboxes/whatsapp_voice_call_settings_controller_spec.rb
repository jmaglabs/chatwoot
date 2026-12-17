require 'rails_helper'

RSpec.describe 'WhatsApp voice call settings API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:channel) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
  end
  let(:url) { "/api/v1/accounts/#{account.id}/inboxes/#{channel.inbox.id}/whatsapp_voice_call_settings" }
  let(:setup_service) { instance_double(Whatsapp::WebhookSetupService, register_callback: true) }

  before { allow(Whatsapp::WebhookSetupService).to receive(:new).and_return(setup_service) }

  it 'shows the switch and the webhook URL' do
    get url, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to include('enabled' => false, 'phone_number' => channel.phone_number)
    expect(response.parsed_body['webhook_url']).to end_with("/webhooks/whatsapp/#{channel.phone_number}")
  end

  it 'turns "Receber ligações" on and off' do
    patch url, params: { enabled: true }, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['enabled']).to be(true)
    expect(channel.reload.provider_config).to include('receive_voice_calls' => true, 'calling_enabled' => true)

    patch url, params: { enabled: false }, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['enabled']).to be(false)
    expect(channel.reload.receive_voice_calls?).to be(false)
  end

  it 'turns "Fazer ligações" on and off without touching "Receber ligações"' do
    patch url, params: { enabled: true }, headers: admin.create_new_auth_token, as: :json
    patch url, params: { outbound_enabled: true }, headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body).to include('enabled' => true, 'outbound_enabled' => true)
    expect(channel.reload.make_voice_calls?).to be(true)

    patch url, params: { outbound_enabled: false }, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body).to include('enabled' => true, 'outbound_enabled' => false)
  end

  it 're-subscribes the webhook of embedded-signup inboxes' do
    channel.update!(provider_config: channel.provider_config.merge('source' => 'embedded_signup', 'business_account_id' => 'WABA'))

    patch url, params: { enabled: true }, headers: admin.create_new_auth_token, as: :json

    expect(setup_service).to have_received(:register_callback)
  end

  it 'is limited to administrators' do
    create(:inbox_member, inbox: channel.inbox, user: agent)
    patch url, params: { enabled: true }, headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)
  end

  it 'refuses inboxes that are not WhatsApp Cloud API' do
    api_inbox = create(:channel_api, account: account).inbox
    get "/api/v1/accounts/#{account.id}/inboxes/#{api_inbox.id}/whatsapp_voice_call_settings", headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unprocessable_entity)
  end
end
