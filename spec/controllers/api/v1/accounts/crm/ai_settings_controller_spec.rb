require 'rails_helper'

RSpec.describe 'CRM AI settings API', type: :request do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:other_admin) { create(:user, account: create(:account), role: :administrator) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/ai_settings" }
  let(:fixture_key) { 'fixture-account-key-9xYz' }

  describe 'GET /crm/ai_settings' do
    it 'returns the defaults with AI on, no budget and no key' do
      get path, headers: admin.create_new_auth_token

      expect(response).to have_http_status(:ok)
      body = response.parsed_body
      expect(body['settings']).to include('id' => nil, 'enabled' => true, 'monthly_budget_cents' => nil,
                                          'provider' => nil, 'model' => nil, 'alert_threshold_percent' => 80,
                                          'api_key_present' => false, 'api_key_hint' => nil, 'api_base_url' => nil,
                                          'openrouter_api_key_present' => false, 'openrouter_api_key_hint' => nil,
                                          'encryption_available' => true)
      expect(body['usage']).to include('budget_cents' => nil, 'spent_cents' => 0.0, 'percent_used' => nil,
                                       'calls_total' => 0, 'features' => [], 'timezone' => 'America/Sao_Paulo')
      expect(body['provider_status']).to include('configured' => false, 'default_provider' => 'openai', 'effective_model' => 'gpt-6-luna',
                                                 'agents' => [])
      expect(body['provider_status']['providers'].pluck('id')).to eq(%w[openai anthropic gemini])
      expect(body['blocked_reason']).to eq('provider_missing')
      expect(CrmAiSetting.count).to eq(0)
    end

    it 'ignores a platform key: only the account key counts' do
      create(:installation_config, name: 'CAPTAIN_OPEN_AI_API_KEY', value: 'fixture-platform-key')

      get path, headers: admin.create_new_auth_token

      expect(response.parsed_body['provider_status']).to include('configured' => false)
      expect(response.parsed_body['blocked_reason']).to eq('provider_missing')
    end

    it 'summarizes this month of the account without exposing the key' do
      create(:crm_ai_setting, :active, :with_api_key, account: account, api_key: fixture_key, model: 'gpt-6-luna')
      create(:crm_ai_usage, account: account, feature: 'agent', cost_cents: 2_000)
      create(:crm_ai_usage, account: account, feature: 'agent', status: 'error', error_code: 'timeout', cost_cents: 500)
      create(:crm_ai_usage, account: account, feature: 'router', status: 'blocked_budget', cost_cents: 0)
      create(:crm_ai_usage, account: account, feature: 'agent', cost_cents: 999, created_at: 2.months.ago)
      create(:crm_ai_usage, feature: 'agent', cost_cents: 7_777)

      get path, headers: admin.create_new_auth_token

      expect(response).to have_http_status(:ok)
      body = response.parsed_body
      expect(body['settings']).to include('api_key_present' => true, 'api_key_hint' => '9xYz')
      expect(body['usage']).to include('budget_cents' => 10_000, 'spent_cents' => 2_500.0, 'remaining_cents' => 7_500.0,
                                       'percent_used' => 25.0, 'threshold_reached' => false, 'calls_total' => 3)
      expect(body['usage']['features']).to eq([
                                                { 'feature' => 'agent', 'calls' => 2, 'ok' => 1, 'errors' => 1, 'blocked' => 0,
                                                  'cost_cents' => 2_500.0 },
                                                { 'feature' => 'router', 'calls' => 1, 'ok' => 0, 'errors' => 0, 'blocked' => 1,
                                                  'cost_cents' => 0.0 }
                                              ])
      expect(body['provider_status']).to include('configured' => true, 'effective_provider' => 'openai',
                                                 'effective_model' => 'gpt-6-luna')
      expect(body['blocked_reason']).to be_nil
      expect(response.body).not_to include(fixture_key)
    end
  end

  describe 'PATCH /crm/ai_settings' do
    it 'saves provider, key and model, and returns only the end of the key' do
      patch path, params: { crm_ai_setting: { enabled: true, provider: 'anthropic', model: 'claude-sonnet-5', api_key: fixture_key } },
                  headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      setting = CrmAiSetting.find_by!(account: account)
      expect(setting).to have_attributes(enabled: true, monthly_budget_cents: nil, provider: 'anthropic', model: 'claude-sonnet-5',
                                         api_key: fixture_key, api_key_hint: '9xYz')
      expect(setting.api_key_updated_at).to be_present
      expect(setting.read_attribute_before_type_cast(:api_key)).not_to include(fixture_key)
      expect(response.parsed_body['provider_status']).to include('configured' => true, 'effective_provider' => 'anthropic')
      expect(response.parsed_body['blocked_reason']).to be_nil
      expect(response.body).not_to include(fixture_key)
    end

    it 'keeps the saved key when the key field comes blank' do
      setting = create(:crm_ai_setting, :with_api_key, account: account, api_key: fixture_key)

      patch path, params: { crm_ai_setting: { api_key: '', model: 'gpt-6-sol' } }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(setting.reload).to have_attributes(api_key: fixture_key, model: 'gpt-6-sol')
    end

    it 'asks for the new key when the provider changes' do
      setting = create(:crm_ai_setting, :with_api_key, account: account, api_key: fixture_key)

      patch path, params: { crm_ai_setting: { provider: 'gemini' } }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['message']).to eq(I18n.t('crm_ai_settings.errors.api_key_for_provider'))
      expect(setting.reload.provider).to eq('openai')

      patch path, params: { crm_ai_setting: { provider: 'gemini', api_key: 'fixture-gemini-key-AbCd' } },
                  headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:ok)
      expect(setting.reload).to have_attributes(provider: 'gemini', api_key_hint: 'AbCd')
    end

    it 'lists the agents with a chosen model and resets the ones the new provider does not offer' do
      create(:crm_ai_setting, :with_api_key, account: account, api_key: fixture_key)
      agent = create(:crm_ai_agent, account: account, name: 'Luna', model: 'gpt-6-sol')
      create(:crm_ai_agent, account: account, name: 'Sem modelo')

      get path, headers: admin.create_new_auth_token
      expect(response.parsed_body['provider_status']['agents'])
        .to eq(['id' => agent.id, 'name' => 'Luna', 'model' => 'gpt-6-sol', 'provider' => 'openai'])

      patch path, params: { crm_ai_setting: { provider: 'anthropic', api_key: 'fixture-anthropic-key-AbCd' } },
                  headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body['provider_status']).to include('effective_model' => 'claude-haiku-4-5', 'agents' => [])
      expect(agent.reload.model).to be_nil
    end

    it 'refuses to store a key when the server has no encryption keys' do
      allow(CrmAiSetting).to receive(:encryption_available?).and_return(false)

      patch path, params: { crm_ai_setting: { api_key: fixture_key } }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['message']).to eq(I18n.t('crm_ai_settings.errors.encryption_unavailable'))
      expect(CrmAiSetting.count).to eq(0)
    end

    it 'rejects an API address that points to an internal network or is not https' do
      { 'https://127.0.0.1/v1' => :api_base_url_internal_address, 'https://metadata.google.internal/v1' => :api_base_url_internal_address,
        'http://api.example.com/v1' => :api_base_url_https_required, 'https://user:pass@api.example.com' => :api_base_url_credentials_in_url,
        'https://api.example.com:8080/v1' => :api_base_url_port_not_allowed }.each do |url, error|
        patch path, params: { crm_ai_setting: { api_base_url: url } }, headers: admin.create_new_auth_token, as: :json

        expect(response).to have_http_status(:unprocessable_content), url
        expect(response.parsed_body['message']).to eq(I18n.t("crm_ai_settings.errors.#{error}")), url
      end

      patch path, params: { crm_ai_setting: { api_base_url: 'https://llm.example.com/v1/' } }, headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:ok)
      expect(CrmAiSetting.sole.api_base_url).to eq('https://llm.example.com/v1')
    end

    it 'lets the account set, change and clear its optional budget and alert' do
      setting = create(:crm_ai_setting, :active, :with_api_key, account: account, threshold_alerted_at: 1.day.ago)

      patch path, params: { crm_ai_setting: { monthly_budget_cents: 15_000, alert_threshold_percent: 90 } },
                  headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(setting.reload).to have_attributes(monthly_budget_cents: 15_000, alert_threshold_percent: 90, threshold_alerted_at: nil)

      patch path, params: { crm_ai_setting: { monthly_budget_cents: '' } }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(setting.reload).to have_attributes(monthly_budget_cents: nil, alert_threshold_percent: 90)
      expect(response.parsed_body['blocked_reason']).to be_nil

      patch path, params: { crm_ai_setting: { monthly_budget_cents: -5 } }, headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['message']).to eq(I18n.t('crm_ai_settings.errors.budget_invalid'))
    end

    it 'logs who changed the key or the budget, never the key itself' do
      patch path, params: { crm_ai_setting: { api_key: fixture_key, monthly_budget_cents: 5_000 } },
                  headers: admin.create_new_auth_token, as: :json

      audit = Audited::Audit.where(auditable_type: 'CrmAiSetting').sole
      expect(audit).to have_attributes(user: admin, associated: account)
      expect(audit.audited_changes).to include('api_key_hint' => '9xYz', 'monthly_budget_cents' => 5_000)
      expect(audit.audited_changes).not_to have_key('api_key')
      expect(Audited::Audit.where(auditable_type: 'CrmAiSetting').pluck(:audited_changes).to_json).not_to include(fixture_key)
    end

    it 'rejects invalid values with a readable message' do
      patch path, params: { crm_ai_setting: { provider: 'custom' } }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['message']).to eq(I18n.t('crm_ai_settings.errors.provider_invalid'))
      expect(CrmAiSetting.count).to eq(0)
    end

    it 'does not log the first save of the account side in the audit log' do
      patch path, params: { crm_ai_setting: { self_learning_enabled: true } }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(Audited::Audit.where(auditable_type: 'CrmAiSetting')).to be_empty
    end

    it 'turns self-learning on, which starts off' do
      patch path, params: { crm_ai_setting: { self_learning_enabled: true, self_learning_checked_until: Time.current } },
                  headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body['settings']).to include('self_learning_enabled' => true)
      expect(CrmAiSetting.sole).to have_attributes(self_learning_enabled: true, self_learning_checked_until: nil)
    end

    it 'ignores attributes outside the form' do
      patch path, params: { crm_ai_setting: { enabled: true, account_id: other_admin.accounts.first.id,
                                              threshold_alerted_at: Time.current, api_key_hint: 'zzzz' } },
                  headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(CrmAiSetting.sole).to have_attributes(account_id: account.id, threshold_alerted_at: nil, api_key_hint: nil)
    end
  end

  describe 'OpenRouter key' do
    let(:openrouter_key) { 'fixture-openrouter-key-Rt7q' }

    it 'saves it encrypted, returns only its end and keeps it on a blank field' do
      patch path, params: { crm_ai_setting: { openrouter_api_key: openrouter_key } }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['settings']).to include('openrouter_api_key_present' => true, 'openrouter_api_key_hint' => 'Rt7q')
      expect(response.body).not_to include(openrouter_key)
      expect(CrmAiSetting.sole.openrouter_api_key).to eq(openrouter_key)

      patch path, params: { crm_ai_setting: { openrouter_api_key: '' } }, headers: admin.create_new_auth_token, as: :json
      expect(CrmAiSetting.sole.openrouter_api_key).to eq(openrouter_key)
    end

    it 'logs only the end of the key' do
      patch path, params: { crm_ai_setting: { openrouter_api_key: openrouter_key } }, headers: admin.create_new_auth_token, as: :json

      audit = Audited::Audit.where(auditable_type: 'CrmAiSetting').sole
      expect(audit).to have_attributes(user: admin, associated: account)
      expect(audit.audited_changes).to include('openrouter_api_key_hint' => 'Rt7q')
      expect(audit.audited_changes.to_json).not_to include(openrouter_key)
    end

    it 'removes it' do
      create(:crm_ai_setting, :with_openrouter_key, account: account)

      delete "#{path}/openrouter_api_key", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(CrmAiSetting.sole).to have_attributes(openrouter_api_key: nil, openrouter_api_key_hint: nil)
      expect(response.parsed_body['settings']).to include('openrouter_api_key_present' => false)
    end

    it 'tests it with a free key check' do
      create(:crm_ai_setting, :with_openrouter_key, account: account)
      stub_request(:get, 'https://openrouter.ai/api/v1/key')
        .with(headers: { 'Authorization' => 'Bearer fixture-openrouter-key' }).to_return(status: 401, body: '{}')

      post "#{path}/test_openrouter", headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body).to eq('ok' => false, 'error_code' => 'unauthorized')
    end
  end

  describe 'DELETE /crm/ai_settings/api_key' do
    it 'removes the key, which stops the AI' do
      setting = create(:crm_ai_setting, :active, :with_api_key, account: account)

      delete "#{path}/api_key", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(setting.reload).to have_attributes(api_key: nil, api_key_hint: nil, api_key_updated_at: nil)
      expect(response.parsed_body['blocked_reason']).to eq('provider_missing')
    end
  end

  describe 'POST /crm/ai_settings/test_connection' do
    let(:llm) { instance_double(RubyLLM::Chat) }

    before do
      create(:crm_ai_setting, :with_api_key, account: account)
      allow(llm).to receive(:with_max_output_tokens).and_return(llm)
    end

    def stub_chat
      allow(Crm::Ai::AccountProvider).to receive(:new).and_wrap_original do |original, *args, **options|
        original.call(*args, **options).tap { |provider| allow(provider).to receive(:chat).and_return(llm) }
      end
    end

    it 'answers ok when the provider replies, without recording usage' do
      allow(llm).to receive(:ask).and_return(RubyLLM::Message.new(role: :assistant, content: 'OK'))
      stub_chat

      expect { post "#{path}/test_connection", headers: admin.create_new_auth_token, as: :json }.not_to change(CrmAiUsage, :count)

      expect(response.parsed_body).to eq('ok' => true, 'error_code' => nil)
    end

    it 'returns the error code when the key is refused' do
      allow(llm).to receive(:ask).and_raise(RubyLLM::UnauthorizedError.new('fixture'))
      stub_chat

      post "#{path}/test_connection", headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body).to eq('ok' => false, 'error_code' => 'unauthorized')
    end

    it 'refuses an API address that now resolves to an internal network' do
      CrmAiSetting.sole.update!(api_base_url: 'https://llm.example.com/v1')
      allow(Resolv).to receive(:getaddresses).with('llm.example.com').and_return(['10.0.0.5'])

      post "#{path}/test_connection", headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body).to eq('ok' => false, 'error_code' => 'endpoint_blocked')
    end
  end

  it 'is only for administrators of the account' do
    [[agent.create_new_auth_token, :unauthorized], [other_admin.create_new_auth_token, :unauthorized], [{}, :unauthorized]]
      .each do |headers, status|
      get path, headers: headers
      expect(response).to have_http_status(status)

      patch path, params: { crm_ai_setting: { enabled: true } }, headers: headers, as: :json
      expect(response).to have_http_status(status)

      post "#{path}/test_connection", headers: headers, as: :json
      expect(response).to have_http_status(status)

      delete "#{path}/api_key", headers: headers, as: :json
      expect(response).to have_http_status(status)

      post "#{path}/test_openrouter", headers: headers, as: :json
      expect(response).to have_http_status(status)

      delete "#{path}/openrouter_api_key", headers: headers, as: :json
      expect(response).to have_http_status(status)
    end
    expect(CrmAiSetting.count).to eq(0)
  end

  it 'answers 404 for an account that does not exist' do
    get "/api/v1/accounts/#{Account.maximum(:id).to_i + 1000}/crm/ai_settings", headers: admin.create_new_auth_token

    expect(response).to have_http_status(:not_found)
  end
end
