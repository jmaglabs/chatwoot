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
    expect(response.parsed_body['webhook_url']).to end_with('/webhooks/whatsapp')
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

  describe 'Calling status of the number at Meta' do
    let(:settings_url) { "https://graph.facebook.com/v23.0/#{channel.provider_config['phone_number_id']}/settings" }
    let(:json) { { 'Content-Type' => 'application/json' } }

    it 'reads the status with the inbox token and never returns the token' do
      stub = stub_request(:get, settings_url).with(headers: { 'Authorization' => 'Bearer test_key' })
                                             .to_return(status: 200, body: { calling: { status: 'ENABLED' } }.to_json, headers: json)

      get "#{url}/meta_status", headers: admin.create_new_auth_token, as: :json

      expect(stub).to have_been_requested
      expect(response.parsed_body).to eq('status' => 'ENABLED', 'error' => nil)
      expect(response.body).not_to include('test_key')
    end

    it 'reports an expired token with Meta code 190' do
      stub_request(:get, settings_url).to_return(
        status: 401, headers: json,
        body: { error: { message: 'Error validating access token: Session has expired', code: 190 } }.to_json
      )

      get "#{url}/meta_status", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['status']).to eq('ERROR')
      expect(response.parsed_body['error']).to include('code' => '190')
    end

    it 'reports Meta being unreachable' do
      stub_request(:get, settings_url).to_timeout

      get "#{url}/meta_status", headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body).to include('status' => 'ERROR')
      expect(response.parsed_body['error']).to include('code' => 'network')
    end

    it 'does not call Meta without token or number id' do
      channel.provider_config = channel.provider_config.except('api_key')
      channel.save!(validate: false)

      get "#{url}/meta_status", headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body['error']).to include('code' => 'missing_credentials')
      expect(a_request(:any, /graph.facebook.com/)).not_to have_been_made
    end

    it 'turns Calling on at Meta and reads the status again' do
      post_stub = stub_request(:post, settings_url)
                  .with(body: { calling: { status: 'ENABLED' } }.to_json, headers: { 'Authorization' => 'Bearer test_key' })
                  .to_return(status: 200, body: { success: true }.to_json, headers: json)
      stub_request(:get, settings_url).to_return(status: 200, body: { calling: { status: 'ENABLED' } }.to_json, headers: json)

      post "#{url}/meta_calling", params: { enabled: true }, headers: admin.create_new_auth_token, as: :json

      expect(post_stub).to have_been_requested
      expect(response.parsed_body).to include('status' => 'ENABLED')
    end

    it 'turns Calling off at Meta' do
      post_stub = stub_request(:post, settings_url).with(body: { calling: { status: 'DISABLED' } }.to_json)
                                                   .to_return(status: 200, body: { success: true }.to_json, headers: json)
      stub_request(:get, settings_url).to_return(status: 200, body: { calling: { status: 'DISABLED' } }.to_json, headers: json)

      post "#{url}/meta_calling", params: { enabled: false }, headers: admin.create_new_auth_token, as: :json

      expect(post_stub).to have_been_requested
      expect(response.parsed_body).to include('status' => 'DISABLED')
    end

    it 'returns the Meta error when turning Calling on fails' do
      stub_request(:post, settings_url).to_return(
        status: 400, headers: json, body: { error: { message: 'Business not eligible', code: 100 } }.to_json
      )

      post "#{url}/meta_calling", params: { enabled: true }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['error']).to include('code' => '100', 'message' => 'Business not eligible')
    end

    it 'lets only administrators read or change it' do
      create(:inbox_member, inbox: channel.inbox, user: agent)

      get "#{url}/meta_status", headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)
      post "#{url}/meta_calling", params: { enabled: true }, headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)
      expect(a_request(:any, /graph.facebook.com/)).not_to have_been_made
    end
  end

  describe 'last calls event' do
    it 'is empty before any calls webhook' do
      get url, headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body['last_calls_event_at']).to be_nil
    end

    it 'shows when the last calls webhook arrived' do
      freeze_time do
        channel.mark_voice_call_event_received!

        get url, headers: admin.create_new_auth_token, as: :json

        expect(Time.zone.parse(response.parsed_body['last_calls_event_at'])).to eq(Time.current.change(usec: 0))
      end
    end
  end

  it 'refuses inboxes that are not WhatsApp Cloud API' do
    api_inbox = create(:channel_api, account: account).inbox
    get "/api/v1/accounts/#{account.id}/inboxes/#{api_inbox.id}/whatsapp_voice_call_settings", headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unprocessable_entity)
  end
end
