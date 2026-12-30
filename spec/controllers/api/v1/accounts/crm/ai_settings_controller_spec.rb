require 'rails_helper'

RSpec.describe 'CRM AI settings API', type: :request do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:other_admin) { create(:user, account: create(:account), role: :administrator) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/ai_settings" }
  let(:fixture_key) { 'fixture-account-key-9xYz' }

  describe 'the main AI of the account and its reserves' do
    let!(:openai) { create(:crm_ai_provider_key, account: account, name: 'Loja') }
    let!(:gemini) { create(:crm_ai_provider_key, account: account, provider: 'gemini') }
    let(:chain) do
      [{ provider: 'gemini', key_id: gemini.id, model: 'gemini-3.5-flash-lite' }, { provider: 'openai', key_id: openai.id, model: 'gpt-6-luna' }]
    end

    def save_chain(items, user: admin)
      put path, params: { crm_ai_setting: { ai_chain: items } }, headers: user.create_new_auth_token, as: :json
    end

    it 'saves the list in its order and says who uses it' do
      follower = create(:crm_ai_agent, account: account, name: 'Luna')
      save_chain(chain)
      follower.update!(provider: 'account')
      other = create(:crm_ai_agent, account: account, name: 'Sol')

      get path, headers: admin.create_new_auth_token

      expect(response.parsed_body['settings']['ai_chain']).to eq(chain.map(&:stringify_keys))
      expect(response.parsed_body['account_ai']).to include(
        'ready' => true, 'used_by' => [include('kind' => 'agent', 'id' => follower.id, 'name' => 'Luna')],
        'others' => [include('id' => other.id, 'name' => 'Sol', 'provider' => 'openai')]
      )

      save_chain([])
      expect(response.parsed_body['settings']['ai_chain']).to eq([])
    end

    it 'says what is wrong with the list, and keeps the saved one' do
      save_chain(chain)
      save_chain([chain.first, chain.first])

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['message']).to eq(I18n.t('crm_ai_settings.errors.ai_chain_repeated'))
      expect(CrmAiSetting.find_by(account: account).ai_chain.size).to eq(2)
    end

    it 'puts every agent on the main AI only when there is one, and only for administrators' do
      luna = create(:crm_ai_agent, account: account)
      post "#{path}/use_account_ai", headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unprocessable_content)
      expect(luna.reload.provider).to eq('openai')

      save_chain(chain)
      post "#{path}/use_account_ai", headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)

      post "#{path}/use_account_ai", headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['account_ai']['others']).to eq([])
      expect(luna.reload.provider).to eq('account')
    end
  end

  describe 'GET /crm/ai_settings' do
    it 'returns the defaults with AI on, no budget and no key' do
      get path, headers: admin.create_new_auth_token

      expect(response).to have_http_status(:ok)
      body = response.parsed_body
      expect(body['settings']).to include('id' => nil, 'enabled' => true, 'monthly_budget_cents' => nil,
                                          'ai_chain' => [], 'alert_threshold_percent' => 80,
                                          'encryption_available' => true)
      expect(body['usage']).to include('budget_cents' => nil, 'spent_cents' => 0.0, 'percent_used' => nil,
                                       'calls_total' => 0, 'features' => [], 'timezone' => 'America/Sao_Paulo')
      expect(body['provider_status']).to include('configured' => false)
      expect(body['blocked_reason']).to eq('provider_missing')
      expect(CrmAiSetting.count).to eq(0)
    end

    it 'lists every supported provider, even without a key' do
      get path, headers: admin.create_new_auth_token

      providers = response.parsed_body['provider_status']['providers']
      expect(providers.pluck('id')).to eq(%w[openai anthropic gemini openrouter])
      expect(providers.pluck('takes_audio')).to eq([true, false, true, true])
      expect(providers.pluck('catalog')).to eq([false, false, false, true])
      expect(providers).to all(include('models_without_audio' => be_an(Array), 'models_without_images' => be_an(Array)))
      expect(providers).to all(include('key_present' => false, 'key_hint' => nil, 'agents' => []))
    end

    it 'shows the one OpenRouter key, its switch and everything that uses it, never the key' do
      setting = create(:crm_ai_setting, :active, account: account)
      key = create(:crm_ai_voice_key, account: account, provider: 'openrouter', api_key: 'fixture-openrouter-key-WXYZ')
      setting.update!(ai_chain: [{ provider: 'openrouter', key_id: key.id, model: 'acme/luna-mini' }])
      allow(Crm::Ai::OpenrouterCatalog).to receive(:find).and_return(nil)
      create(:crm_ai_agent, account: account, name: 'Luna', provider: 'openrouter', model: 'acme/luna-mini')
      create(:crm_ai_agent, account: account, name: 'Sol', voice_reply: 'when_audio', voice_provider: 'openrouter',
                            voice_id: 'eleven-v3--sarah')
      create(:crm_ai_agent, account: account, name: 'Mudo', voice_reply: 'off', voice_provider: 'openrouter')
      create(:crm_ai_agent, account: account, name: 'Arte', media_creation: 'images', image_model: 'acme/pintor')

      get path, headers: admin.create_new_auth_token

      status = response.parsed_body['provider_status']
      openrouter = status['providers'].find { |item| item['id'] == 'openrouter' }
      expect(status).to include('configured' => true)
      expect(openrouter).to include('key_present' => true, 'key_hint' => 'WXYZ', 'enabled' => true, 'catalog' => true, 'models' => [],
                                    'default_model' => 'openai/gpt-6-luna',
                                    'agents' => [include('name' => 'Luna')], 'voice_agents' => [include('name' => 'Sol')],
                                    'media_agents' => [include('name' => 'Arte')])
      expect(response.body).not_to include('fixture-openrouter-key')

      key.update!(enabled: false)
      get path, headers: admin.create_new_auth_token

      status = response.parsed_body['provider_status']
      expect(status).to include('configured' => false)
      expect(status['providers'].find { |item| item['id'] == 'openrouter' }).to include('key_present' => true, 'enabled' => false)
    end

    it 'ignores a platform key: only the account key counts' do
      create(:installation_config, name: 'CAPTAIN_OPEN_AI_API_KEY', value: 'fixture-platform-key')

      get path, headers: admin.create_new_auth_token

      expect(response.parsed_body['provider_status']).to include('configured' => false)
      expect(response.parsed_body['blocked_reason']).to eq('provider_missing')
    end

    it 'summarizes this month of the account without exposing the key' do
      create(:crm_ai_setting, :active, :with_api_key, account: account)
      CrmAiProviderKey.sole.update!(api_key: fixture_key)
      create(:crm_ai_usage, account: account, feature: 'agent', cost_cents: 2_000)
      create(:crm_ai_usage, account: account, feature: 'agent', status: 'error', error_code: 'timeout', cost_cents: 500)
      create(:crm_ai_usage, account: account, feature: 'router', status: 'blocked_budget', cost_cents: 0)
      create(:crm_ai_usage, account: account, feature: 'agent', cost_cents: 999, created_at: 2.months.ago)
      create(:crm_ai_usage, feature: 'agent', cost_cents: 7_777)

      get path, headers: admin.create_new_auth_token

      body = response.parsed_body
      expect(body['settings']).to include('ai_chain' => [include('provider' => 'openai', 'model' => 'gpt-6-luna')])
      expect(body['settings'].keys).not_to include('provider', 'model', 'api_key', 'api_key_hint')
      expect(body['provider_status']['providers'].first).to include('id' => 'openai', 'key_present' => true, 'key_hint' => '9xYz')
      expect(body['usage']).to include('budget_cents' => 10_000, 'spent_cents' => 2_500.0, 'remaining_cents' => 7_500.0,
                                       'percent_used' => 25.0, 'threshold_reached' => false, 'calls_total' => 3)
      expect(body['usage']['features']).to eq([
                                                { 'feature' => 'agent', 'calls' => 2, 'ok' => 1, 'errors' => 1, 'blocked' => 0,
                                                  'cost_cents' => 2_500.0 },
                                                { 'feature' => 'router', 'calls' => 1, 'ok' => 0, 'errors' => 0, 'blocked' => 1,
                                                  'cost_cents' => 0.0 }
                                              ])
      expect(body).to include('blocked_reason' => nil, 'provider_status' => include('configured' => true))
      expect(response.body).not_to include(fixture_key)
    end
  end

  describe 'PATCH /crm/ai_settings' do
    it 'no longer takes a choice for AI without an agent, which follows the main AI' do
      setting = create(:crm_ai_setting, :active, :with_api_key, account: account)
      create(:crm_ai_provider_key, account: account, provider: 'anthropic')

      patch path, params: { crm_ai_setting: { agentless_provider: 'anthropic', agentless_model: 'claude-sonnet-5' } },
                  headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['settings'].keys).not_to include('agentless_provider', 'agentless_model')
      expect(setting.reload.agentless_provider).to be_nil
      expect(Crm::Ai::AccountProvider.without_agent(account.reload)).to have_attributes(provider: 'openai', model: 'gpt-6-luna')
    end

    it 'no longer takes a provider, model, key or address for the whole account' do
      patch path, params: { crm_ai_setting: { provider: 'gemini', model: 'gemini-3.5-flash-lite', api_key: fixture_key,
                                              api_base_url: 'https://llm.example.com/v1' } },
                  headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(CrmAiSetting.sole).to have_attributes(provider: nil, model: nil, api_key: nil, api_base_url: nil)
      expect(CrmAiProviderKey.count).to eq(0)
    end

    it 'lets the account set, change and clear its optional budget and alert' do
      setting = create(:crm_ai_setting, :active, :with_api_key, account: account)

      patch path, params: { crm_ai_setting: { monthly_budget_cents: 15_000, alert_threshold_percent: 90 } },
                  headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(setting.reload).to have_attributes(monthly_budget_cents: 15_000, alert_threshold_percent: 90)

      patch path, params: { crm_ai_setting: { monthly_budget_cents: '' } }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(setting.reload).to have_attributes(monthly_budget_cents: nil, alert_threshold_percent: 90)
      expect(response.parsed_body['blocked_reason']).to be_nil

      patch path, params: { crm_ai_setting: { monthly_budget_cents: -5 } }, headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['message']).to eq(I18n.t('crm_ai_settings.errors.budget_invalid'))
    end

    it 'logs who changed the budget' do
      patch path, params: { crm_ai_setting: { monthly_budget_cents: 5_000 } },
                  headers: admin.create_new_auth_token, as: :json

      audit = Audited::Audit.where(auditable_type: 'CrmAiSetting').sole
      expect(audit).to have_attributes(user: admin, associated: account)
      expect(audit.audited_changes).to include('monthly_budget_cents' => 5_000)
    end

    it 'rejects invalid values with a readable message' do
      patch path, params: { crm_ai_setting: { default_agent_provider: 'custom', default_agent_model: 'custom-model' } },
                  headers: admin.create_new_auth_token, as: :json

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

    it 'keeps the memory of the contacts, which starts on, with the cheapest AI of the list', :aggregate_failures do
      get path, headers: admin.create_new_auth_token
      expect(response.parsed_body['settings']).to include('contact_memory_enabled' => true, 'contact_memory_ai' => nil)

      key = create(:crm_ai_provider_key, account: account)
      chain = %w[gpt-6-sol gpt-6-luna].map { |model| { provider: 'openai', key_id: key.id, model: model } }
      patch path, params: { crm_ai_setting: { contact_memory_enabled: false, ai_chain: chain } }, headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body['settings']).to include('contact_memory_enabled' => false,
                                                          'contact_memory_ai' => { 'provider' => 'openai', 'model' => 'gpt-6-luna' })
      expect(CrmAiSetting.sole.contact_memory_enabled).to be(false)
    end

    it 'ignores attributes outside the form' do
      patch path, params: { crm_ai_setting: { enabled: true, account_id: other_admin.accounts.first.id,
                                              api_key_hint: 'zzzz' } },
                  headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(CrmAiSetting.sole).to have_attributes(account_id: account.id, api_key_hint: nil)
    end
  end

  it 'ignores the retired OpenRouter key and keeps the one already saved' do
    create(:crm_ai_setting, :with_openrouter_key, account: account)

    patch path, params: { crm_ai_setting: { enabled: true, openrouter_api_key: 'fixture-other-router-key' } },
                headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.body).not_to include('openrouter_api_key', 'fixture-openrouter-key', 'fixture-other-router-key')
    # The voice key of OpenRouter (Integrações > Voz) is another one: the old key does not fill it.
    expect(response.parsed_body['voice']['providers'].find { |item| item['id'] == 'openrouter' })
      .to include('key_present' => false, 'ready' => false)
    expect(CrmAiSetting.sole.openrouter_api_key).to eq('fixture-openrouter-key')
  end

  describe 'agent defaults and web search' do
    def save(attributes)
      patch path, params: { crm_ai_setting: attributes }, headers: admin.create_new_auth_token, as: :json
    end

    it 'saves the defaults of new agents, the language, the tone and the web search' do
      create(:crm_ai_provider_key, account: account, provider: 'openai')
      create(:crm_ai_web_search_key, account: account, provider: 'tavily')
      create(:crm_ai_web_search_key, account: account, provider: 'firecrawl')

      save(default_agent_provider: 'openai', default_agent_model: 'gpt-6-luna', agent_language: 'pt-BR', agent_tone: 'friendly',
           web_search_allowed: true, web_search_default: true, web_search_max_per_conversation: 8,
           web_search_provider: 'tavily', web_search_fallback_provider: 'firecrawl')

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['settings']).to include(
        'default_agent_provider' => 'openai', 'default_agent_model' => 'gpt-6-luna', 'agent_language' => 'pt-BR', 'agent_tone' => 'friendly',
        'web_search_allowed' => true, 'web_search_default' => true, 'web_search_max_per_conversation' => 8,
        'web_search_provider' => 'tavily', 'web_search_fallback_provider' => 'firecrawl'
      )
      expect(response.parsed_body['web_search']).to include('max_per_conversation_limit' => 50)
    end

    it 'turns web search off for the whole account' do
      save(web_search_allowed: false)

      expect(response).to have_http_status(:ok)
      expect(CrmAiSetting.sole.web_search_allowed).to be(false)
      expect(CrmAiSetting.sole.audits.last.audited_changes).to include('web_search_allowed')
    end

    it 'refuses a service without a key, a limit out of range and an unknown language' do
      save(web_search_provider: 'exa')
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['message']).to eq(I18n.t('crm_ai_settings.errors.web_search_provider_without_key'))

      save(web_search_max_per_conversation: 51)
      expect(response.parsed_body['message']).to eq(I18n.t('crm_ai_settings.errors.web_search_max_invalid'))

      save(agent_language: 'klingon')
      expect(response.parsed_body['message']).to eq(I18n.t('crm_ai_settings.errors.language_invalid'))
    end

    it 'refuses a default provider without a key or without a model' do
      save(default_agent_provider: 'anthropic', default_agent_model: 'claude-haiku-4-5')
      expect(response.parsed_body['message']).to eq(I18n.t('crm_ai_settings.errors.provider_without_key'))

      create(:crm_ai_provider_key, account: account, provider: 'anthropic')
      save(default_agent_provider: 'anthropic', default_agent_model: '')
      expect(response.parsed_body['message']).to eq(I18n.t('crm_ai_settings.errors.default_provider_without_model'))
    end

    it 'drops the reserve when it is the main service and keeps "auto" as no language' do
      create(:crm_ai_web_search_key, account: account, provider: 'tavily')

      save(web_search_provider: 'tavily', web_search_fallback_provider: 'tavily', agent_language: 'auto')

      expect(response.parsed_body['settings']).to include('web_search_fallback_provider' => nil, 'agent_language' => nil)
    end
  end

  it 'is only for administrators of the account' do
    [[agent.create_new_auth_token, :unauthorized], [other_admin.create_new_auth_token, :unauthorized], [{}, :unauthorized]]
      .each do |headers, status|
      get path, headers: headers
      expect(response).to have_http_status(status)

      patch path, params: { crm_ai_setting: { enabled: true } }, headers: headers, as: :json
      expect(response).to have_http_status(status)
    end
    expect(CrmAiSetting.count).to eq(0)
  end

  it 'answers 404 for an account that does not exist' do
    get "/api/v1/accounts/#{Account.maximum(:id).to_i + 1000}/crm/ai_settings", headers: admin.create_new_auth_token

    expect(response).to have_http_status(:not_found)
  end
end
