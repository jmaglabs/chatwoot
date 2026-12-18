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
  let(:settings_url) { "https://graph.facebook.com/v23.0/#{channel.provider_config['phone_number_id']}/settings" }
  let(:json) { { 'Content-Type' => 'application/json' } }
  let(:sip_off) { { 'enabled' => false, 'servers' => [] } }

  def stub_meta_settings(calling)
    stub_request(:get, settings_url).to_return(status: 200, body: { calling: calling }.to_json, headers: json)
  end

  before do
    allow(Whatsapp::WebhookSetupService).to receive(:new).and_return(setup_service)
    stub_meta_settings({ status: 'ENABLED' })
  end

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

  describe '"Fazer ligações" depends on "Receber ligações"' do
    def update_settings(params)
      patch url, params: params, headers: admin.create_new_auth_token, as: :json
    end

    it 'turns both off together and never turns the paid one back on by itself' do
      update_settings(enabled: true)
      update_settings(outbound_enabled: true)

      update_settings(enabled: false)
      expect(response.parsed_body).to include('enabled' => false, 'outbound_enabled' => false)
      expect(channel.reload.provider_config).to include('make_voice_calls' => false)

      update_settings(enabled: true)
      expect(response.parsed_body).to include('enabled' => true, 'outbound_enabled' => false)
    end

    it 'keeps "Fazer ligações" when "Receber ligações" is saved on again' do
      update_settings(enabled: true)
      update_settings(outbound_enabled: true)
      update_settings(enabled: true)

      expect(response.parsed_body).to include('enabled' => true, 'outbound_enabled' => true)
    end

    it 'refuses "Fazer ligações" while "Receber ligações" is off' do
      update_settings(outbound_enabled: true)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to eq('error' => 'receive_calls_off')
      expect(channel.reload.provider_config).not_to include('make_voice_calls')
    end

    it 'refuses turning it on while turning "Receber ligações" off' do
      update_settings(enabled: true)
      update_settings(enabled: false, outbound_enabled: true)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(channel.reload.receive_voice_calls?).to be(true)
    end

    it 'refuses "Fazer ligações" while the account resource is off, but lets it be turned off' do
      update_settings(enabled: true)
      update_settings(outbound_enabled: true)
      allow(AccountModules).to receive(:enabled?).and_call_original
      allow(AccountModules).to receive(:enabled?).with(account, 'whatsapp_outbound_calls').and_return(false)

      update_settings(outbound_enabled: true)
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to eq('error' => 'resource_off')

      update_settings(outbound_enabled: false)
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['outbound_enabled']).to be(false)
    end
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
    it 'reads the status with the inbox token and never returns the token' do
      stub = stub_request(:get, settings_url).with(headers: { 'Authorization' => 'Bearer test_key' })
                                             .to_return(status: 200, body: { calling: { status: 'ENABLED' } }.to_json, headers: json)

      get "#{url}/meta_status", headers: admin.create_new_auth_token, as: :json

      expect(stub).to have_been_requested
      expect(response.parsed_body).to eq('status' => 'ENABLED', 'error' => nil, 'sip' => sip_off)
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

    it 'uses the requested status when Meta accepts but does not send it back' do
      stub_request(:post, settings_url).to_return(status: 200, body: { success: true }.to_json, headers: json)
      stub_request(:get, settings_url).to_return(status: 200, body: {}.to_json, headers: json)

      post "#{url}/meta_calling", params: { enabled: true }, headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body).to eq('status' => 'ENABLED', 'error' => nil, 'sip' => sip_off)
    end

    context 'when Meta says the "calls" field is not subscribed (138018)' do
      let(:refused) do
        { status: 400, headers: json, body: { error: { message: 'No app subscribed to calls', code: 138_018 } }.to_json }
      end
      let(:accepted) { { status: 200, headers: json, body: { success: true }.to_json } }

      before do
        stub_request(:get, settings_url).to_return(status: 200, body: { calling: { status: 'ENABLED' } }.to_json, headers: json)
      end

      it 'subscribes it and tries once more on embedded-signup inboxes' do
        channel.update!(provider_config: channel.provider_config.merge('source' => 'embedded_signup', 'business_account_id' => 'WABA'))
        post_stub = stub_request(:post, settings_url).to_return(refused, accepted)

        post "#{url}/meta_calling", params: { enabled: true }, headers: admin.create_new_auth_token, as: :json

        expect(setup_service).to have_received(:register_callback).with(with_calls: true)
        expect(post_stub).to have_been_requested.twice
        expect(response.parsed_body).to include('status' => 'ENABLED')
      end

      it 'explains the error when the subscription does not work' do
        channel.update!(provider_config: channel.provider_config.merge('source' => 'embedded_signup', 'business_account_id' => 'WABA'))
        allow(setup_service).to receive(:register_callback).with(with_calls: true).and_raise(StandardError, 'refused')
        post_stub = stub_request(:post, settings_url).to_return(refused)

        post "#{url}/meta_calling", params: { enabled: true }, headers: admin.create_new_auth_token, as: :json

        expect(post_stub).to have_been_requested.once
        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body['error']).to include('code' => '138018')
      end

      it 'only explains the error on manual inboxes, which subscribe in the Meta app' do
        channel.provider_config = channel.provider_config.except('source')
        channel.save!(validate: false)
        post_stub = stub_request(:post, settings_url).to_return(refused, accepted)

        post "#{url}/meta_calling", params: { enabled: true }, headers: admin.create_new_auth_token, as: :json

        expect(setup_service).not_to have_received(:register_callback).with(with_calls: true)
        expect(post_stub).to have_been_requested.once
        expect(response.parsed_body['error']).to include('code' => '138018')
      end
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

  describe 'number still tied to another calling system (SIP)' do
    let(:servers) { [{ app_id: 123, hostname: 'sip.example.com', port: 5061, sip_user_password: 'sip-secret' }] }
    let(:sip_on) { { status: 'ENABLED', sip: { status: 'ENABLED', servers: servers } } }
    let(:sip_off_body) { { calling: { sip: { status: 'DISABLED' } } }.to_json }

    def post_as(user, path, params = {})
      post "#{url}/#{path}", params: params, headers: user.create_new_auth_token, as: :json
    end

    def update_settings(params)
      patch url, params: params, headers: admin.create_new_auth_token, as: :json
    end

    it 'tells the server name, never its credentials, and does not ask Meta for them' do
      stub_meta_settings(sip_on)

      get "#{url}/meta_status", headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body).to eq('status' => 'ENABLED', 'error' => nil,
                                         'sip' => { 'enabled' => true, 'servers' => ['sip.example.com'] })
      expect(response.body).not_to include('sip-secret')
      expect(a_request(:get, /include_sip_credentials/)).not_to have_been_made
    end

    it 'sees no conflict when only the stored servers are left' do
      stub_meta_settings({ status: 'ENABLED', sip: { status: 'DISABLED', servers: servers } })

      get "#{url}/meta_status", headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body['sip']).to eq('enabled' => false, 'servers' => ['sip.example.com'])
    end

    it 'refuses to turn anything on here' do
      stub_meta_settings(sip_on)
      post_stub = stub_request(:post, settings_url)

      update_settings(enabled: true)
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to eq('error' => 'sip_active')
      expect(channel.reload.receive_voice_calls?).to be(false)

      post_as(admin, 'meta_calling', enabled: true)
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to eq('error' => 'sip_active')
      expect(post_stub).not_to have_been_requested
    end

    it 'refuses "Fazer ligações" but lets everything be turned off' do
      update_settings(enabled: true)
      stub_meta_settings(sip_on)

      update_settings(outbound_enabled: true)
      expect(response.parsed_body).to eq('error' => 'sip_active')
      expect(channel.reload.make_voice_calls?).to be(false)

      update_settings(enabled: false)
      expect(response).to have_http_status(:ok)
      expect(channel.reload.receive_voice_calls?).to be(false)
    end

    it 'does not block when Meta cannot be read' do
      stub_request(:get, settings_url).to_timeout

      update_settings(enabled: true)

      expect(response).to have_http_status(:ok)
      expect(channel.reload.receive_voice_calls?).to be(true)
    end

    it 'turns SIP off, keeps the stored servers and reads Meta again' do
      post_stub = stub_request(:post, settings_url).with(body: sip_off_body)
                                                   .to_return(status: 200, body: { success: true }.to_json, headers: json)
      stub_meta_settings({ status: 'DISABLED', sip: { status: 'DISABLED', servers: servers } })

      post_as(admin, 'meta_sip_off')

      expect(post_stub).to have_been_requested.once
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include('status' => 'DISABLED', 'sip' => { 'enabled' => false, 'servers' => ['sip.example.com'] })
    end

    it 'does not say it worked when Meta still shows SIP on or cannot be read' do
      stub_request(:post, settings_url).to_return(status: 200, body: { success: true }.to_json, headers: json)

      stub_meta_settings(sip_on)
      post_as(admin, 'meta_sip_off')
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['error']).to include('code' => 'sip_still_active')

      stub_request(:get, settings_url).to_timeout
      post_as(admin, 'meta_sip_off')
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['error']).to include('code' => 'sip_unconfirmed')
    end

    it 'returns the Meta error when SIP cannot be turned off' do
      stub_request(:post, settings_url).to_return(status: 400, headers: json, body: { error: { message: 'Not allowed', code: 10 } }.to_json)

      post_as(admin, 'meta_sip_off')

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['error']).to include('code' => '10')
    end

    it 'lets only administrators turn it off' do
      create(:inbox_member, inbox: channel.inbox, user: agent)
      post_stub = stub_request(:post, settings_url)

      post_as(agent, 'meta_sip_off')

      expect(response).to have_http_status(:unauthorized)
      expect(post_stub).not_to have_been_requested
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

  describe '"Gravar ligações" and "Transcrever ligações"' do
    let(:choices) { { record: true, transcribe: false, purpose: '  melhorar o   atendimento ', language: 'pt' } }

    def save(changes = {})
      patch url, params: { capture: choices.merge(changes) }, headers: admin.create_new_auth_token, as: :json
    end

    before { channel.update_receive_voice_calls!(true) }

    it 'starts with both off and the announcement in Portuguese', :aggregate_failures do
      get url, headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body['capture']).to eq('record' => false, 'transcribe' => false, 'purpose' => '', 'language' => 'pt')
      expect(response.parsed_body['capture_languages']).to include('pt', 'en_US', 'es_ES')
    end

    it 'saves each one on its own and keeps the purpose when both go off', :aggregate_failures do
      save
      expect(response.parsed_body['capture'])
        .to eq('record' => true, 'transcribe' => false, 'purpose' => 'melhorar o atendimento', 'language' => 'pt')
      save(record: false, transcribe: true, language: 'es')
      expect(response.parsed_body['capture']).to include('record' => false, 'transcribe' => true, 'language' => 'es')
      save(record: false, transcribe: false)
      expect(channel.reload.voice_call_capture_params).to eq({})
      expect(channel.voice_call_capture_settings).to include(purpose: 'melhorar o atendimento')
    end

    it 'goes off with "Receber ligações" and does not come back on by itself', :aggregate_failures do
      save(transcribe: true)
      [false, true].each { |value| patch url, params: { enabled: value }, headers: admin.create_new_auth_token, as: :json }

      expect(response.parsed_body['enabled']).to be(true)
      expect(response.parsed_body['capture'])
        .to eq('record' => false, 'transcribe' => false, 'purpose' => 'melhorar o atendimento', 'language' => 'pt')
    end

    it 'refuses what Meta would refuse in the call', :aggregate_failures do
      { { purpose: ' ' } => 'purpose_required', { purpose: 'a' * 251 } => 'purpose_too_long',
        { language: 'ja' } => 'language_invalid' }.each do |changes, code|
        save(changes)
        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.body).to include(code)
      end
      expect(channel.reload.record_voice_calls?).to be(false)
    end

    it 'needs "Receber ligações" to turn on, never to turn off', :aggregate_failures do
      save
      channel.reload.update_receive_voice_calls!(false)
      save
      expect(response.body).to include('receive_calls_off')
      save(record: false)
      expect(response).to have_http_status(:ok)
      expect(channel.reload.record_voice_calls?).to be(false)
    end

    it 'is only for administrators' do
      create(:inbox_member, inbox: channel.inbox, user: agent)
      patch url, params: { capture: choices }, headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)
    end
  end
end
