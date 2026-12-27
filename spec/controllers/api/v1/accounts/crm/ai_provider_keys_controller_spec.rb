require 'rails_helper'

RSpec.describe 'CRM AI provider keys API', type: :request do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:other_admin) { create(:user, account: create(:account), role: :administrator) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/ai_provider_keys" }
  let(:fixture_key) { 'fixture-account-key-9xYz' }

  def save_key(provider, headers: admin.create_new_auth_token, **attributes)
    put "#{path}/#{provider}", params: { crm_ai_provider_key: attributes }, headers: headers, as: :json
  end

  def provider_row(provider)
    response.parsed_body['provider_status']['providers'].find { |row| row['id'] == provider }
  end

  describe 'PUT /crm/ai_provider_keys/:provider' do
    it 'saves one key per provider and returns only the end of each one' do
      save_key('openai', api_key: fixture_key)
      save_key('anthropic', api_key: 'fixture-anthropic-key-AbCd')

      expect(response).to have_http_status(:ok)
      expect(provider_row('openai')).to include('key_present' => true, 'key_hint' => '9xYz', 'agents' => [])
      expect(provider_row('anthropic')).to include('key_present' => true, 'key_hint' => 'AbCd', 'default_model' => 'claude-haiku-4-5')
      expect(provider_row('gemini')).to include('key_present' => false, 'key_hint' => nil)
      expect(response.body).not_to include('fixture-')
      expect(CrmAiProviderKey.where(account: account).pluck(:provider)).to contain_exactly('openai', 'anthropic')
    end

    it 'keeps the saved key when the field comes blank' do
      allow(Integrations::ExternalContactLookup::EndpointPolicy).to receive(:violation).and_return(nil)
      key = create(:crm_ai_provider_key, account: account, api_key: fixture_key)

      save_key('openai', api_key: '', api_base_url: 'https://llm.example.com/v1/')

      expect(response).to have_http_status(:ok)
      expect(key.reload).to have_attributes(api_key: fixture_key, api_base_url: 'https://llm.example.com/v1')
    end

    it 'asks for the key on the first save' do
      save_key('gemini', api_key: '')

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['message']).to eq(I18n.t('crm_ai_settings.errors.api_key_blank'))
      expect(CrmAiProviderKey.count).to eq(0)
    end

    it 'refuses to store a key when the server has no encryption keys' do
      allow(CrmAiSetting).to receive(:encryption_available?).and_return(false)

      save_key('openai', api_key: fixture_key)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['message']).to eq(I18n.t('crm_ai_settings.errors.encryption_unavailable'))
    end

    it 'rejects an API address that points to an internal network or is not https' do
      { 'https://127.0.0.1/v1' => :api_base_url_internal_address, 'https://metadata.google.internal/v1' => :api_base_url_internal_address,
        'http://api.example.com/v1' => :api_base_url_https_required, 'https://user:pass@api.example.com' => :api_base_url_credentials_in_url,
        'https://api.example.com:8080/v1' => :api_base_url_port_not_allowed }.each do |url, error|
        save_key('openai', api_key: fixture_key, api_base_url: url)

        expect(response).to have_http_status(:unprocessable_content), url
        expect(response.parsed_body['message']).to eq(I18n.t("crm_ai_settings.errors.#{error}")), url
      end
    end

    it 'logs who saved the key, never the key itself' do
      save_key('openai', api_key: fixture_key)

      audit = Audited::Audit.where(auditable_type: 'CrmAiProviderKey').sole
      expect(audit).to have_attributes(user: admin, associated: account)
      expect(audit.audited_changes).to include('provider' => 'openai', 'api_key_hint' => '9xYz')
      expect(audit.to_json).not_to include(fixture_key)

      get "/api/v1/accounts/#{account.id}/audit_logs", headers: admin.create_new_auth_token
      expect(response.body).not_to include(fixture_key)
    end
  end

  describe 'several keys of the same provider' do
    let!(:first) { create(:crm_ai_provider_key, account: account, api_key: 'fixture-first-key-1111') }

    def add_key(**attributes)
      post path, params: { crm_ai_provider_key: attributes }, headers: admin.create_new_auth_token, as: :json
    end

    it 'adds one with its name, and changes or removes only the one asked' do
      add_key(provider: 'openai', name: 'Reserva', api_key: 'fixture-second-key-2222')

      expect(response).to have_http_status(:ok)
      expect(provider_row('openai')['keys'].map { |key| key.values_at('name', 'key_hint') }).to eq([[nil, '1111'], %w[Reserva 2222]])
      expect(response.body).not_to include('fixture-')
      second = CrmAiProviderKey.order(:id).last

      save_key(second.id, name: 'Loja nova')
      expect(second.reload).to have_attributes(name: 'Loja nova', api_key: 'fixture-second-key-2222')

      delete "#{path}/#{first.id}", headers: admin.create_new_auth_token, as: :json
      expect(CrmAiProviderKey.where(account: account)).to contain_exactly(second)
      expect(provider_row('openai')).to include('key_present' => true, 'key_hint' => '2222')
    end

    it 'says when there are too many, and refuses OpenRouter, whose keys are kept with the voices' do
      stub_const('CrmAiAccountKey::MAX_PER_PROVIDER', 1)
      add_key(provider: 'openai', api_key: 'fixture-second-key-2222')
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['message']).to eq(I18n.t('crm_ai_settings.errors.keys_too_many', count: 1))

      add_key(provider: 'openrouter', api_key: 'fixture-second-key-2222')
      expect(response).to have_http_status(:not_found)
    end

    it 'does not reach a key of another account' do
      foreign = create(:crm_ai_provider_key, account: other_admin.accounts.first)

      save_key(foreign.id, api_key: 'fixture-stolen-key-3333')
      expect(response).to have_http_status(:not_found)
      delete "#{path}/#{foreign.id}", headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:not_found)
      expect(foreign.reload.api_key).to eq('fixture-provider-key')
    end
  end

  describe 'DELETE /crm/ai_provider_keys/:provider' do
    it 'stops the agents that use that provider and leaves the others working' do
      create(:crm_ai_setting, :active, :with_api_key, account: account)
      create(:crm_ai_provider_key, account: account, provider: 'anthropic')
      stopped = create(:crm_ai_agent, account: account, name: 'Luna')
      working = create(:crm_ai_agent, account: account, name: 'Sol', provider: 'anthropic', model: 'claude-haiku-4-5')

      get "/api/v1/accounts/#{account.id}/crm/ai_settings", headers: admin.create_new_auth_token
      expect(provider_row('openai')).to include('agents' => [{ 'id' => stopped.id, 'name' => 'Luna' }], 'agentless' => true)

      delete "#{path}/openai", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(provider_row('openai')).to include('key_present' => false, 'key_hint' => nil)
      expect(response.parsed_body['provider_status']).to include('configured' => true, 'agentless_ready' => false)
      expect(stopped.reload).to have_attributes(provider: 'openai', model: 'gpt-6-luna')
      expect([stopped, working].map { |item| Crm::Ai::AccountProvider.for_agent(item).configured? }).to eq([false, true])

      get "/api/v1/accounts/#{account.id}/crm/ai_agents", headers: admin.create_new_auth_token
      expect(response.parsed_body['payload'].to_h { |item| [item['name'], item['provider_ready']] }).to eq('Luna' => false, 'Sol' => true)
    end

    it 'answers the same when there is no key' do
      delete "#{path}/gemini", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
    end
  end

  describe 'POST /crm/ai_provider_keys/:provider/test_connection' do
    let(:llm) { instance_double(RubyLLM::Chat) }

    before { allow(llm).to receive(:with_max_output_tokens).and_return(llm) }

    def stub_chat
      allow(Crm::Ai::AccountProvider).to receive(:new).and_wrap_original do |original, *args, **options|
        original.call(*args, **options).tap { |provider| allow(provider).to receive(:chat).and_return(llm) }
      end
    end

    def test_connection(provider)
      post "#{path}/#{provider}/test_connection", headers: admin.create_new_auth_token, as: :json
      response.parsed_body
    end

    it 'tests the key of that provider with its usual model, without recording usage' do
      create(:crm_ai_provider_key, account: account, provider: 'gemini')
      allow(llm).to receive(:ask).and_return(RubyLLM::Message.new(role: :assistant, content: 'OK'))
      stub_chat

      expect { expect(test_connection('gemini')).to eq('ok' => true, 'error_code' => nil) }.not_to change(CrmAiUsage, :count)
      expect(Crm::Ai::AccountProvider).to have_received(:new).with(account, provider: 'gemini', model: 'gemini-3.5-flash-lite',
                                                                            key: CrmAiProviderKey.sole)
    end

    it 'uses a model in use when the key has its own API address' do
      allow(Integrations::ExternalContactLookup::EndpointPolicy).to receive(:violation).and_return(nil)
      create(:crm_ai_provider_key, account: account, api_base_url: 'https://llm.example.com/v1')
      create(:crm_ai_agent, account: account, model: 'llama-fixture')
      allow(llm).to receive(:ask).and_return(RubyLLM::Message.new(role: :assistant, content: 'OK'))
      stub_chat

      test_connection('openai')
      expect(Crm::Ai::AccountProvider).to have_received(:new).with(account, provider: 'openai', model: 'llama-fixture', key: CrmAiProviderKey.sole)
    end

    it 'returns the error code when the key is refused or missing' do
      expect(test_connection('anthropic')).to eq('ok' => false, 'error_code' => 'provider_missing')

      create(:crm_ai_provider_key, account: account)
      allow(llm).to receive(:ask).and_raise(RubyLLM::UnauthorizedError.new('fixture'))
      stub_chat
      expect(test_connection('openai')).to eq('ok' => false, 'error_code' => 'unauthorized')
    end

    it 'refuses an API address that now resolves to an internal network' do
      create(:crm_ai_provider_key, account: account, api_base_url: 'https://llm.example.com/v1')
      allow(Resolv).to receive(:getaddresses).with('llm.example.com').and_return(['10.0.0.5'])

      expect(test_connection('openai')).to eq('ok' => false, 'error_code' => 'endpoint_blocked')
    end
  end

  it 'answers 404 for a provider that is not supported' do
    save_key('openrouter', api_key: fixture_key)
    expect(response).to have_http_status(:not_found)

    delete "#{path}/openrouter", headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)
  end

  it 'is only for administrators of the account' do
    create(:crm_ai_provider_key, account: account)

    [agent.create_new_auth_token, other_admin.create_new_auth_token, {}].each do |headers|
      save_key('openai', headers: headers, api_key: fixture_key)
      expect(response).to have_http_status(:unauthorized)
      delete "#{path}/openai", headers: headers, as: :json
      expect(response).to have_http_status(:unauthorized)
      post "#{path}/openai/test_connection", headers: headers, as: :json
      expect(response).to have_http_status(:unauthorized)
    end
    expect(CrmAiProviderKey.sole.api_key).to eq('fixture-provider-key')
  end
end
