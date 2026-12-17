require 'rails_helper'

RSpec.describe 'External contact lookup API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:path) { "/api/v1/accounts/#{account.id}/integrations/external_contact_lookup" }
  let(:contact) { create(:contact, account: account, phone_number: '+5541999990000', email: 'maria@example.com') }
  let(:conversation) { create(:conversation, account: account, contact: contact) }
  let(:json_headers) { { 'Content-Type' => 'application/json' } }
  let(:settings) { { enabled: true, system_name: 'CRM Exemplo', endpoint_url: 'https://crm.example.com/api/chatwoot/lookup' } }

  before do
    # Load the model first, so `encrypts` follows the real keys of this machine (none in CI).
    Integrations::Hook.name
    allow(Chatwoot).to receive(:encryption_configured?).and_return(true)
    allow(Resolv).to receive(:getaddresses).and_call_original
    allow(Resolv).to receive(:getaddresses).with('crm.example.com').and_return(['93.184.216.34'])
    Redis::Alfred.with { |conn| conn.keys('external_contact_lookup:*').each { |key| conn.del(key) } }
  end

  def create_hook(status: 'enabled', for_account: account)
    create(:integrations_hook, :external_contact_lookup, account: for_account, status: status, access_token: 'token-ficticio-123')
  end

  def stub_endpoint(body: { found: true, name: 'Maria Exemplo', fields: [] }.to_json, status: 200)
    stub_request(:get, %r{\Ahttps://crm\.example\.com/api/chatwoot/lookup}).to_return(status: status, body: body, headers: json_headers)
  end

  describe 'settings' do
    it 'rejects unauthenticated users and agents' do
      get path
      expect(response).to have_http_status(:unauthorized)

      get path, headers: agent.create_new_auth_token
      expect(response).to have_http_status(:unauthorized)

      patch path, params: { external_contact_lookup: settings }, headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)
      expect(account.hooks.where(app_id: 'external_contact_lookup')).to be_empty
    end

    it 'shows an empty configuration to administrators' do
      get path, headers: admin.create_new_auth_token

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include('available' => true, 'configured' => false, 'enabled' => false, 'access_token' => nil)
    end

    it 'saves the settings and returns the generated token to administrators' do
      patch path, params: { external_contact_lookup: settings }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      body = response.parsed_body
      expect(body).to include('configured' => true, 'enabled' => true, 'system_name' => 'CRM Exemplo',
                              'endpoint_url' => 'https://crm.example.com/api/chatwoot/lookup')
      expect(body['access_token']).to be_present
      expect(account.hooks.find_by(app_id: 'external_contact_lookup').access_token).to eq(body['access_token'])
    end

    it 'explains an unsafe endpoint' do
      patch path, params: { external_contact_lookup: settings.merge(endpoint_url: 'http://169.254.169.254/latest/meta-data/') },
                  headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.body).to include(I18n.t('errors.external_contact_lookup.endpoint.https_required'))
    end

    it 'does not save anything without encryption keys' do
      allow(Chatwoot).to receive(:encryption_configured?).and_return(false)

      patch path, params: { external_contact_lookup: settings }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['error']).to eq('encryption_unavailable')
      expect(account.hooks.where(app_id: 'external_contact_lookup')).to be_empty

      get path, headers: admin.create_new_auth_token
      expect(response.parsed_body).to include('available' => false, 'access_token' => nil)
    end

    it 'generates another token' do
      hook = create_hook

      post "#{path}/regenerate_token", headers: admin.create_new_auth_token

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['access_token']).not_to eq('token-ficticio-123')
      expect(hook.reload.access_token).to eq(response.parsed_body['access_token'])

      post "#{path}/regenerate_token", headers: agent.create_new_auth_token
      expect(response).to have_http_status(:unauthorized)
    end

    it 'is hidden from the generic hooks API' do
      hook = create_hook

      patch "/api/v1/accounts/#{account.id}/integrations/hooks/#{hook.id}", params: { settings: { endpoint_url: 'https://evil.example.com' } },
                                                                            headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'POST test' do
    before { create_hook }

    it 'calls the endpoint with the test data and shows the result' do
      stub = stub_endpoint

      post "#{path}/test", params: { lookup_test: { phone: '+55 (41) 99999-0000' } }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(stub.with(query: { phone: '+5541999990000' })).to have_been_requested
      expect(response.parsed_body).to include('status' => 'found', 'sent_params' => ['phone'])
      expect(response.parsed_body['duration_ms']).to be_a(Integer)
    end

    it 'shows HTTP errors and contract warnings to the administrator' do
      stub_endpoint(status: 500, body: 'erro')
      post "#{path}/test", params: { lookup_test: { email: 'maria@example.com' } }, headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body).to include('status' => 'error', 'error_code' => 'http_status', 'http_status' => 500)

      stub_endpoint(body: { found: true, name: 'Maria', fields: [{ label: 'X', value: 'Y', type: 'html' }] }.to_json)
      post "#{path}/test", params: { lookup_test: { email: 'maria@example.com' } }, headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body['warnings']).to eq([{ 'code' => 'unknown_type', 'position' => 1 }])
    end

    it 'validates the test data' do
      post "#{path}/test", params: { lookup_test: { phone: '123' } }, headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body).to eq('error' => 'invalid_phone')

      post "#{path}/test", params: { lookup_test: { email: 'not-an-email' } }, headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body).to eq('error' => 'invalid_email')

      post "#{path}/test", params: { lookup_test: {} }, headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body).to eq('error' => 'missing_test_data')
      expect(a_request(:any, /.*/)).not_to have_been_made
    end

    it 'is only for administrators' do
      post "#{path}/test", params: { lookup_test: { phone: '+5541999990000' } }, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'GET lookup' do
    let(:lookup_path) { "#{path}/lookup" }

    it 'returns the answer to an agent of the inbox without the token or the URL' do
      create_hook
      create(:inbox_member, inbox: conversation.inbox, user: agent)
      stub_endpoint

      get lookup_path, params: { conversation_id: conversation.display_id }, headers: agent.create_new_auth_token

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include('status' => 'found', 'system_name' => 'CRM Exemplo',
                                              'conversation_id' => conversation.display_id, 'contact_id' => contact.id)
      expect(response.body).not_to include('token-ficticio-123', 'crm.example.com', 'access_token')
    end

    it 'denies agents without access to the conversation inbox' do
      create_hook
      stub_endpoint

      get lookup_path, params: { conversation_id: conversation.display_id }, headers: agent.create_new_auth_token

      expect(response).to have_http_status(:unauthorized)
      expect(a_request(:any, /.*/)).not_to have_been_made
    end

    it 'does not look up a conversation of another account' do
      create_hook
      other_conversation = create(:conversation)

      get lookup_path, params: { conversation_id: other_conversation.display_id }, headers: admin.create_new_auth_token

      expect(response).to have_http_status(:not_found)
    end

    it 'does not use the integration of another account' do
      create_hook(for_account: create(:account))

      get lookup_path, params: { conversation_id: conversation.display_id }, headers: admin.create_new_auth_token

      expect(response).to have_http_status(:not_found)
    end

    it 'returns not found when the integration is disabled or the keys are missing' do
      create_hook(status: 'disabled')
      get lookup_path, params: { conversation_id: conversation.display_id }, headers: admin.create_new_auth_token
      expect(response).to have_http_status(:not_found)

      account.hooks.find_by(app_id: 'external_contact_lookup').update!(status: 'enabled')
      allow(Chatwoot).to receive(:encryption_configured?).and_return(false)
      get lookup_path, params: { conversation_id: conversation.display_id }, headers: admin.create_new_auth_token
      expect(response).to have_http_status(:not_found)
      expect(a_request(:any, /.*/)).not_to have_been_made
    end

    it 'uses the cache and refreshes on request' do
      create_hook
      stub_endpoint

      get lookup_path, params: { conversation_id: conversation.display_id }, headers: admin.create_new_auth_token
      get lookup_path, params: { conversation_id: conversation.display_id }, headers: admin.create_new_auth_token
      expect(response.parsed_body['cached']).to be(true)

      get lookup_path, params: { conversation_id: conversation.display_id, refresh: true }, headers: admin.create_new_auth_token
      expect(response.parsed_body['cached']).to be(false)
      expect(a_request(:get, /crm\.example\.com/)).to have_been_made.twice
    end

    it 'hides HTTP details from agents' do
      create_hook
      stub_endpoint(status: 503, body: 'erro')

      get lookup_path, params: { conversation_id: conversation.display_id }, headers: admin.create_new_auth_token

      expect(response.parsed_body).to include('status' => 'error', 'error_code' => 'http_status')
      expect(response.parsed_body).not_to have_key('http_status')
    end

    it 'rejects an invalid conversation id' do
      create_hook

      get lookup_path, params: { conversation_id: 'abc' }, headers: admin.create_new_auth_token

      expect(response).to have_http_status(:unprocessable_entity)
    end
  end

  it 'filters the test contact data and the token from the logs' do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    filtered = filter.filter('lookup_test' => { 'phone' => '+5541999990000', 'email' => 'maria@example.com', 'identifier' => 'CLI-1' },
                             'access_token' => 'token-ficticio-123')

    expect(filtered.to_s).not_to include('5541999990000', 'maria@example.com', 'CLI-1', 'token-ficticio-123')
  end
end
