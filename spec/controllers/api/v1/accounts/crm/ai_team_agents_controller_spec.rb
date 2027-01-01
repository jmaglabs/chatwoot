require 'rails_helper'

RSpec.describe 'CRM AI team agents API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/ai_team_agents" }

  it 'lists every agent with the defaults and what the person may ask', :aggregate_failures do
    get path, headers: agent.create_new_auth_token

    expect(response).to have_http_status(:ok)
    payload = response.parsed_body['payload']
    expect(payload.pluck('kind')).to eq(CrmAiTeamAgent::KINDS)
    expect(payload.first).to include('kind' => 'coordinator', 'enabled' => false, 'allowed' => false, 'acts' => true)
    expect(payload.second).to include('kind' => 'analyst', 'enabled' => true, 'autonomy' => 'suggest', 'available' => true,
                                      'allowed' => false, 'acts' => false)
    expect(payload.third).to include('kind' => 'prospector', 'available' => true)
    expect(payload.fourth).to include('kind' => 'qualifier', 'available' => true)
    expect(payload.find { |item| item['kind'] == 'organizer' }).to include('available' => true, 'acts' => false, 'suggests' => true)
    expect(response.parsed_body).to have_key('ai_ready')
  end

  it 'lets administrators switch an agent and set its autonomy and limits' do
    patch "#{path}/prospector", params: { enabled: false, autonomy: 'limited', daily_limit: 5, monthly_limit: 50,
                                          business_hours_only: false },
                                headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(CrmAiTeamAgent.find_by(account: account, kind: 'prospector'))
      .to have_attributes(enabled: false, autonomy: 'limited', daily_limit: 5, monthly_limit: 50, business_hours_only: false)
  end

  it 'keeps a read-only agent on suggest and refuses wrong values' do
    patch "#{path}/analyst", params: { autonomy: 'auto' }, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['autonomy']).to eq('suggest')

    patch "#{path}/prospector", params: { autonomy: 'everything' }, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unprocessable_content)

    patch "#{path}/nobody", params: { enabled: false }, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)
  end

  it 'keeps the Criador de agentes at most on "Age com limite"' do
    get path, headers: admin.create_new_auth_token
    builder = response.parsed_body['payload'].find { |row| row['kind'] == 'builder' }
    expect(builder).to include('autonomies' => %w[suggest limited], 'permission' => 'ai_agent_manage', 'acts' => true)
    expect(builder['rules']).to eq(Crm::AiTeam::Catalog.rules('builder'))

    patch "#{path}/builder", params: { autonomy: 'auto' }, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body['message']).to eq(I18n.t('crm_ai_team.errors.autonomy_not_allowed'))

    patch "#{path}/builder", params: { autonomy: 'limited' }, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['autonomy']).to eq('limited')
  end

  it 'is changed by administrators only' do
    patch "#{path}/analyst", params: { enabled: false }, headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unauthorized)
    expect(CrmAiTeamAgent.count).to eq(0)
  end

  describe 'the Auditor' do
    it 'shows the switch of the daily audit and stays out of the Central' do
      get path, headers: admin.create_new_auth_token

      auditor = response.parsed_body['payload'].find { |row| row['kind'] == 'auditor' }
      expect(auditor).to include('enabled' => false, 'chat' => false, 'instructions' => true, 'acts' => false, 'allowed' => true)
    end

    it 'switches the daily audit on and off, keeping its criteria' do
      patch "#{path}/auditor", params: { enabled: true }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['enabled']).to be(true)
      expect(CrmAiAuditSetting.find_by(account: account).enabled).to be(true)
      criteria = CrmAiAuditCriterion.where(account_id: account.id).pluck(:id)
      expect(criteria.size).to eq(5)

      patch "#{path}/auditor", params: { enabled: false }, headers: admin.create_new_auth_token, as: :json
      expect(CrmAiAuditSetting.find_by(account: account).enabled).to be(false)
      expect(CrmAiAuditCriterion.where(account_id: account.id).pluck(:id)).to eq(criteria)
    end

    it 'follows a switch made on the audit page' do
      CrmAiAuditSetting.for!(account).update!(enabled: true)

      get path, headers: admin.create_new_auth_token

      expect(response.parsed_body['payload'].find { |row| row['kind'] == 'auditor' }['enabled']).to be(true)
    end

    it 'is changed by administrators only, as the audit' do
      role = create(:custom_role, account: account, permissions: %w[conversation_manage ai_agent_manage])
      agent.account_users.find_by(account: account).update!(custom_role: role)

      patch "#{path}/auditor", params: { enabled: true }, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(CrmAiAuditSetting.find_by(account: account)).to be_nil
    end
  end

  describe 'the Agente geral' do
    it 'is switched on by administrators only' do
      role = create(:custom_role, account: account, permissions: %w[conversation_manage ai_agent_manage])
      agent.account_users.find_by(account: account).update!(custom_role: role)

      patch "#{path}/coordinator", params: { enabled: true, autonomy: 'auto' }, headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)
      expect(CrmAiTeamAgent.find_by(account: account, kind: 'coordinator')).to be_nil

      patch "#{path}/coordinator", params: { enabled: true }, headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:ok)
    end
  end

  describe 'the Curador e Auditor' do
    it 'follows "Aprender com as conversas" and shows its pace' do
      create(:crm_ai_setting, :active, account: account, self_learning_enabled: true)
      create(:crm_knowledge_suggestion, account: account)

      get path, headers: admin.create_new_auth_token

      curator = response.parsed_body['payload'].find { |row| row['kind'] == 'curator' }
      expect(curator).to include('enabled' => true, 'allowed' => true, 'acts' => false)
      expect(curator['learning']).to include('schedule' => 'daily', 'daily_limit' => nil, 'confirm_cents' => 100, 'pending' => 1,
                                             'running' => false)
      expect(curator['learning']['daily']).to include('average_per_day' => 0, 'daily_cents' => 0.0, 'last_round' => nil)
    end

    it 'switches the learning and saves its pace, keeping the pending suggestions' do
      setting = create(:crm_ai_setting, :active, account: account)
      suggestion = create(:crm_knowledge_suggestion, account: account)

      patch "#{path}/curator", params: { enabled: true, learning_schedule: 'on_demand', learning_daily_limit: 25,
                                         learning_confirm_cents: 250 },
                               headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(setting.reload).to have_attributes(self_learning_enabled: true, self_learning_schedule: 'on_demand',
                                                self_learning_daily_limit: 25, self_learning_confirm_cents: 250)

      patch "#{path}/curator", params: { enabled: false }, headers: admin.create_new_auth_token, as: :json
      expect(setting.reload.self_learning_enabled).to be(false)
      expect(suggestion.reload.status).to eq('pending')

      patch "#{path}/curator", params: { learning_daily_limit: 0 }, headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unprocessable_content)
      expect(setting.reload.self_learning_daily_limit).to eq(25)
    end

    it 'shows the Auditor and the Treinador inside its card and takes instructions for learning' do
      get path, headers: admin.create_new_auth_token

      rows = response.parsed_body['payload'].index_by { |row| row['kind'] }
      expect(rows['auditor']).to include('merged_into' => 'curator', 'own_switch' => true)
      expect(rows['trainer']).to include('merged_into' => 'curator', 'own_switch' => false, 'chat' => false)
      expect(rows['curator']).to include('merged_into' => nil, 'instructions' => true, 'own_switch' => true)

      patch "#{path}/curator", params: { custom_instructions: 'Aprenda os preços.' }, headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:ok)
      expect(CrmAiTeamAgent.for(account, 'curator').custom_instructions).to eq('Aprenda os preços.')
    end

    it 'has one limit for everything it reads, saved only once' do
      setting = create(:crm_ai_setting, :active, account: account)
      audit = CrmAiAuditSetting.for!(account)

      patch "#{path}/curator", params: { learning_daily_limit: 150 }, headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:ok)
      expect(setting.reload.self_learning_daily_limit).to eq(150)
      expect(Crm::Ai::DailyLimit.new(account).left).to eq(150)
      expect(audit.reload.daily_limit).to be_nil

      patch "#{path}/curator", params: { learning_daily_limit: 100_001 }, headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unprocessable_content)
      expect(setting.reload.self_learning_daily_limit).to eq(150)
    end

    it 'reads all the conversations when the limit is left empty' do
      setting = create(:crm_ai_setting, :active, account: account, self_learning_daily_limit: 150)

      patch "#{path}/curator", params: { learning_daily_limit: '' }, headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:ok)
      expect(setting.reload.self_learning_daily_limit).to be_nil

      # Another change leaves the choice as it is.
      patch "#{path}/curator", params: { learning_confirm_cents: 300 }, headers: admin.create_new_auth_token, as: :json
      expect(setting.reload).to have_attributes(self_learning_daily_limit: nil, self_learning_confirm_cents: 300)
    end

    it 'is changed by administrators only' do
      patch "#{path}/curator", params: { enabled: true }, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(CrmAiSetting.find_by(account: account)&.self_learning_enabled).to be_falsey
    end
  end

  describe 'custom instructions' do
    it 'saves them, logs each version and goes back to the default' do
      patch "#{path}/analyst", params: { custom_instructions: 'Compare sempre com a semana passada.' },
                               headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include('custom_instructions' => 'Compare sempre com a semana passada.', 'max_instructions' => 2_000)
      activity = CrmAiTeamActivity.last
      expect(activity).to have_attributes(agent_kind: 'analyst', kind: 'settings', status: 'done', user_id: admin.id,
                                          summary: I18n.t('crm_ai_team.instructions.saved'))
      expect(activity.payload['instructions']).to eq('Compare sempre com a semana passada.')

      patch "#{path}/analyst", params: { custom_instructions: '' }, headers: admin.create_new_auth_token, as: :json

      expect(CrmAiTeamAgent.for(account, 'analyst').custom_instructions).to eq('')
      expect(CrmAiTeamActivity.last).to have_attributes(kind: 'settings', summary: I18n.t('crm_ai_team.instructions.reset'))
      expect(CrmAiTeamActivity.last.payload['instructions']).to eq('')
    end

    it 'does not log a save that leaves them the same' do
      patch "#{path}/analyst", params: { enabled: false }, headers: admin.create_new_auth_token, as: :json

      expect(CrmAiTeamActivity.count).to eq(0)
    end

    it 'refuses them for an agent of fixed rules and when too long' do
      patch "#{path}/prospector", params: { custom_instructions: 'Só clínicas.' }, headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['message']).to eq(I18n.t('crm_ai_team.errors.no_instructions'))

      patch "#{path}/qualifier", params: { custom_instructions: 'x' * 2_001 }, headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unprocessable_content)
      expect(CrmAiTeamActivity.count).to eq(0)
    end
  end
end
