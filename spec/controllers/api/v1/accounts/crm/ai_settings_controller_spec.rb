require 'rails_helper'

RSpec.describe 'CRM AI settings API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:other_admin) { create(:user, account: create(:account), role: :administrator) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/ai_settings" }

  around { |example| with_modified_env(CRM_TRIAGE_PILOT_OPENAI_API_KEY: nil) { example.run } }

  describe 'GET /crm/ai_settings' do
    it 'returns the defaults with AI on, no budget and no provider configured' do
      get path, headers: admin.create_new_auth_token

      expect(response).to have_http_status(:ok)
      body = response.parsed_body
      expect(body['settings']).to include('id' => nil, 'enabled' => true, 'monthly_budget_cents' => nil,
                                          'provider' => nil, 'model' => nil, 'alert_threshold_percent' => 80)
      expect(body['usage']).to include('budget_cents' => nil, 'spent_cents' => 0.0, 'percent_used' => nil,
                                       'calls_total' => 0, 'features' => [], 'timezone' => 'America/Sao_Paulo')
      expect(body['provider_status']).to include('configured' => false, 'default_provider' => 'openai', 'effective_model' => nil)
      expect(body['provider_status']['providers'].pluck('id')).to eq(%w[openai anthropic gemini])
      expect(body['blocked_reason']).to eq('no_budget')
      expect(CrmAiSetting.count).to eq(0)
    end

    it 'summarizes this month of the account without exposing keys' do
      create(:installation_config, name: 'CAPTAIN_OPEN_AI_API_KEY', value: 'fixture-provider-key')
      create(:installation_config, name: 'CAPTAIN_OPEN_AI_MODEL', value: 'gpt-6-luna')
      create(:crm_ai_setting, :active, account: account, monthly_budget_cents: 10_000)
      create(:crm_ai_usage, account: account, feature: 'agent', cost_cents: 2_000)
      create(:crm_ai_usage, account: account, feature: 'agent', status: 'error', error_code: 'timeout', cost_cents: 500)
      create(:crm_ai_usage, account: account, feature: 'router', status: 'blocked_budget', cost_cents: 0)
      create(:crm_ai_usage, account: account, feature: 'agent', cost_cents: 999, created_at: 2.months.ago)
      create(:crm_ai_usage, feature: 'agent', cost_cents: 7_777)

      get path, headers: admin.create_new_auth_token

      expect(response).to have_http_status(:ok)
      body = response.parsed_body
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
      expect(body['provider_status']['providers'].first).to include('id' => 'openai', 'configured' => true)
      expect(body['blocked_reason']).to be_nil
      expect(response.body).not_to include('fixture-provider-key')
    end
  end

  describe 'PATCH /crm/ai_settings' do
    it 'creates and updates the settings of the account, but not the budget' do
      create(:installation_config, name: 'CRM_TRIAGE_ANTHROPIC_API_KEY', value: 'fixture-provider-key')

      patch path, params: { crm_ai_setting: { enabled: true, provider: 'anthropic', model: 'claude-sonnet-5' } },
                  headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      setting = CrmAiSetting.find_by!(account: account)
      expect(setting).to have_attributes(enabled: true, monthly_budget_cents: nil, alert_threshold_percent: 80,
                                         provider: 'anthropic', model: 'claude-sonnet-5')
      expect(response.parsed_body['provider_status']).to include('configured' => true, 'effective_provider' => 'anthropic')

      setting.update!(monthly_budget_cents: 15_000, alert_threshold_percent: 90)
      patch path, params: { crm_ai_setting: { enabled: false, provider: nil, model: '' } },
                  headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(setting.reload).to have_attributes(enabled: false, provider: nil, model: nil, monthly_budget_cents: 15_000,
                                                alert_threshold_percent: 90)
      expect(response.parsed_body['settings']).to include('monthly_budget_cents' => 15_000, 'alert_threshold_percent' => 90)
      expect(CrmAiSetting.count).to eq(1)
    end

    it 'refuses to change the budget or the alert, which belong to Super Admin' do
      setting = create(:crm_ai_setting, :active, account: account, monthly_budget_cents: 10_000)

      [{ monthly_budget_cents: 15_000 }, { monthly_budget_cents: nil }, { monthly_budget_cents: -5 },
       { alert_threshold_percent: 90 }, { alert_threshold_percent: 90, provider: 'openai' }].each do |changes|
        patch path, params: { crm_ai_setting: changes }, headers: admin.create_new_auth_token, as: :json

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.parsed_body['message']).to eq(I18n.t('crm_ai_settings.errors.budget_locked'))
      end
      expect(setting.reload).to have_attributes(monthly_budget_cents: 10_000, alert_threshold_percent: 80, provider: nil)
    end

    it 'refuses a budget on an account without saved settings' do
      patch path, params: { crm_ai_setting: { enabled: true, monthly_budget_cents: 100 } },
                  headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(CrmAiSetting.count).to eq(0)
    end

    it 'accepts the saved budget values sent back unchanged' do
      setting = create(:crm_ai_setting, :active, account: account, monthly_budget_cents: 10_000)

      patch path, params: { crm_ai_setting: { monthly_budget_cents: '10000', alert_threshold_percent: 80, provider: 'openai' } },
                  headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(setting.reload).to have_attributes(monthly_budget_cents: 10_000, provider: 'openai')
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
                                              threshold_alerted_at: Time.current } },
                  headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(CrmAiSetting.sole).to have_attributes(account_id: account.id, threshold_alerted_at: nil)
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
