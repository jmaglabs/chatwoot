require 'rails_helper'

RSpec.describe 'CRM Meta Conversions API settings', type: :request do
  include_context 'with the Meta CAPI module on'

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:url) { "/api/v1/accounts/#{account.id}/crm/meta_connection" }
  let(:permissions_url) { 'https://graph.facebook.com/v27.0/me/permissions' }
  let(:granted) do
    { data: %w[whatsapp_business_management whatsapp_business_manage_events].map { |name| { permission: name, status: 'granted' } } }.to_json
  end

  def whatsapp_inbox(target_account = account)
    create(:channel_whatsapp, account: target_account, provider: 'whatsapp_cloud', sync_templates: false,
                              validate_provider_config: false).inbox
  end

  describe 'GET' do
    it 'shows the defaults and the WhatsApp inboxes without saving a row' do
      inbox = whatsapp_inbox

      get url, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include('module_enabled' => true, 'enabled' => false, 'ready' => false,
                                              'token_configured' => false, 'token_hint' => nil, 'token_status' => 'missing',
                                              'terms_accepted' => false)
      expect(response.parsed_body['inboxes']).to contain_exactly(include('id' => inbox.id, 'waba_id' => '123456789',
                                                                         'unsupported_reason' => nil, 'dataset_id' => nil))
      expect(CrmMetaConnection.count).to eq(0)
    end

    it 'shows the module off by default for an existing account' do
      allow(MetaCapi::Gate).to receive(:module_on?).and_call_original

      get url, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include('module_enabled' => false, 'enabled' => false, 'ready' => false)
    end

    it 'never answers with the token' do
      create(:crm_meta_connection, :configured, account: account)

      get url, headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body['token_configured']).to be(true)
      expect(response.body).not_to include('EAAtesttoken123')
      expect(response.parsed_body).not_to have_key('access_token')
    end

    it 'shows only the last characters of the token' do
      create(:crm_meta_connection, :configured, account: account)

      get url, headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body['token_hint']).to eq('n123')
    end

    it 'is only for administrators of the account' do
      get url, headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)

      other_admin = create(:user, account: create(:account), role: :administrator)
      get url, headers: other_admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'PATCH' do
    it 'saves a new token, checks it with Meta and never echoes it' do
      stub_request(:get, permissions_url).with(headers: { 'Authorization' => 'Bearer EAAnewtoken' }).to_return(status: 200, body: granted)

      patch url, params: { meta_connection: { token: ' EAAnewtoken ', test_event_code: 'TEST123' } },
                 headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include('EAAnewtoken')
      expect(response.parsed_body).to include('token_configured' => true, 'token_status' => 'ok', 'test_event_code' => 'TEST123')
      expect(CrmMetaConnection.find_by(account: account).access_token).to eq('EAAnewtoken')
    end

    it 'turns sending on only with a token and the accepted terms' do
      patch url, params: { meta_connection: { enabled: true } }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['attributes']).to include('access_token', 'terms_version')

      create(:crm_meta_connection, account: account, access_token: 'EAAtesttoken123', token_status: 'ok')
      patch url, params: { meta_connection: { enabled: true, accept_terms: true } }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include('enabled' => true, 'ready' => true, 'terms_accepted' => true)
      expect(response.parsed_body['terms_accepted_by']).to include('id' => admin.id)
    end

    it 'removes the token and turns sending off' do
      create(:crm_meta_connection, :configured, account: account, enabled: true)

      patch url, params: { meta_connection: { remove_token: true } }, headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body).to include('token_configured' => false, 'token_hint' => nil, 'token_status' => 'missing',
                                              'enabled' => false)
    end

    it 'is only for administrators' do
      patch url, params: { meta_connection: { currency: 'USD' } }, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'POST check_token' do
    it 'asks Meta again' do
      connection = create(:crm_meta_connection, :configured, account: account)
      stub_request(:get, permissions_url).to_return(status: 400, body: { error: { message: 'Session has expired', code: 190 } }.to_json)

      post "#{url}/check_token", headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body).to include('token_status' => 'invalid', 'ready' => false)
      expect(connection.reload.token_status).to eq('invalid')
    end

    it 'needs a saved token' do
      post "#{url}/check_token", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(a_request(:any, /graph\.facebook\.com/)).not_to have_been_made
    end

    context 'with an Instagram login and no pasted token' do
      let!(:channel) { create(:channel_instagram, account: account, auth_type: 'unified_login', access_token: 'login_secret') }

      def check(user: admin)
        post "#{url}/check_token", headers: user.create_new_auth_token, as: :json
      end

      it 'says that the login reads the ads, without the token and without turning the Conversions API on' do
        account.enable_features!('crm_ads')
        stub_request(:get, permissions_url).with(headers: { 'Authorization' => 'Bearer login_secret' })
                                           .to_return(body: { data: [{ permission: 'ads_read', status: 'granted' }] }.to_json)
        stub_request(:get, %r{graph\.facebook\.com/v[\d.]+/me/adaccounts})
          .to_return(body: { data: [{ account_id: '11', currency: 'BRL', timezone_name: 'America/Sao_Paulo', account_status: 1 }] }.to_json)

        check

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body['ads']['login']).to eq('inbox_id' => channel.inbox.id, 'inbox_name' => channel.inbox.name, 'status' => 'ok')
        expect(response.parsed_body['ads']['accounts'].pluck('external_id')).to eq(['11'])
        expect(response.parsed_body).to include('enabled' => false, 'ready' => false, 'token_configured' => false)
        expect(response.body).not_to include('login_secret')
      end

      it 'is only for administrators and needs the Ads module' do
        check(user: agent)
        expect(response).to have_http_status(:unauthorized)

        account.disable_features!('crm_ads')
        check
        expect(response).to have_http_status(:unprocessable_entity)
        expect(a_request(:any, /graph\.facebook\.com/)).not_to have_been_made
      end
    end
  end

  describe 'POST test_event' do
    it 'sends the test event and shows the result' do
      inbox = whatsapp_inbox
      create(:crm_meta_connection, :configured, account: account, test_event_code: 'TEST123')
      create(:crm_meta_dataset, inbox: inbox)
      stub = stub_request(:post, 'https://graph.facebook.com/v27.0/111222333444/events').to_return(status: 200, body: '{}')

      post "#{url}/test_event", params: { inbox_id: inbox.id }, headers: admin.create_new_auth_token, as: :json

      expect(stub).to have_been_requested
      expect(response.parsed_body['test_result']).to include('ok' => true)
      expect(response.parsed_body['last_test']).to include('status' => 'ok')
    end

    it 'explains what is missing without calling Meta' do
      inbox = whatsapp_inbox
      create(:crm_meta_connection, :configured, account: account)

      post "#{url}/test_event", params: { inbox_id: inbox.id }, headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body['test_result']).to include('ok' => false)
      expect(a_request(:any, /graph\.facebook\.com/)).not_to have_been_made
    end

    it 'does not use an inbox of another account' do
      create(:crm_meta_connection, :configured, account: account, test_event_code: 'TEST123')

      post "#{url}/test_event", params: { inbox_id: whatsapp_inbox(create(:account)).id }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'inbox datasets' do
    let(:inbox) { whatsapp_inbox }

    it 'saves the dataset of an inbox' do
      patch "#{url}/inboxes/#{inbox.id}", params: { meta_dataset: { dataset_id: ' 123456789012 ', enabled: false } },
                                          headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['inboxes'].sole).to include('dataset_id' => '123456789012', 'enabled' => false)
    end

    it 'refuses ids that are not numbers' do
      patch "#{url}/inboxes/#{inbox.id}", params: { meta_dataset: { dataset_id: 'abc' } }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
    end

    it 'links the dataset with Meta' do
      create(:crm_meta_connection, :configured, account: account)
      stub_request(:get, 'https://graph.facebook.com/v27.0/123456789/dataset')
        .to_return(status: 200, body: { data: [{ id: '555666777888' }] }.to_json)

      post "#{url}/inboxes/#{inbox.id}/link_dataset", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['inboxes'].sole).to include('dataset_id' => '555666777888')
    end

    it 'shows the Meta error when linking fails' do
      create(:crm_meta_connection, :configured, account: account)
      stub_request(:get, 'https://graph.facebook.com/v27.0/123456789/dataset')
        .to_return(status: 403, body: { error: { message: 'Missing permission', code: 200 } }.to_json)

      post "#{url}/inboxes/#{inbox.id}/link_dataset", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['message']).to eq('Missing permission')
    end

    it 'is only for administrators and for inboxes of the account' do
      patch "#{url}/inboxes/#{inbox.id}", params: { meta_dataset: { enabled: false } }, headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)

      other_inbox = whatsapp_inbox(create(:account))
      patch "#{url}/inboxes/#{other_inbox.id}", params: { meta_dataset: { enabled: false } }, headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:not_found)
    end
  end
end
