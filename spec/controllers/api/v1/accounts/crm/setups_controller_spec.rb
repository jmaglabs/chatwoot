require 'rails_helper'

RSpec.describe 'CRM Configuração inicial API', type: :request do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/setup" }

  describe 'GET /crm/setup' do
    it 'summarizes what the account already has' do
      inbox = create(:inbox, account: account, name: 'Site da loja')
      create(:crm_ai_provider_key, account: account, provider: 'anthropic')
      create(:crm_ai_setting, account: account, monthly_budget_cents: 1_000)
      create(:inbox, name: 'Outra conta')

      get path, headers: admin.create_new_auth_token

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq(
        'status' => 'pending',
        'inboxes' => [{ 'id' => inbox.id, 'name' => 'Site da loja', 'channel_type' => inbox.channel_type }],
        'ai_providers' => ['anthropic'],
        'monthly_budget_cents' => 1_000,
        'ai_agents_count' => 0
      )
    end

    it 'says the setup is not needed once there is an AI agent' do
      create(:crm_ai_agent, account: account)

      get path, headers: admin.create_new_auth_token

      expect(response.parsed_body).to include('status' => 'not_needed', 'ai_agents_count' => 1)
    end

    it 'is for administrators only' do
      get path, headers: agent.create_new_auth_token

      expect(response).to have_http_status(:unauthorized)
    end

    it 'is closed when the AI agents module is off' do
      account.disable_features!('ai_agents')

      get path, headers: admin.create_new_auth_token

      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'PATCH /crm/setup' do
    it 'finishes the setup' do
      patch path, params: { status: 'done' }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['status']).to eq('done')
      expect(account.reload.custom_attributes['crm_setup']).to include('status' => 'done', 'by' => admin.id)
    end

    it 'skips the setup' do
      patch path, params: { status: 'skipped' }, headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body['status']).to eq('skipped')
      expect(account.reload.crm_setup_status).to eq('skipped')
    end

    it 'refuses any other status' do
      patch path, params: { status: 'pending' }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(account.reload.custom_attributes['crm_setup']).to be_nil
    end

    it 'cannot be changed by an agent' do
      patch path, params: { status: 'skipped' }, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(account.reload.custom_attributes['crm_setup']).to be_nil
    end
  end

  describe 'the user payload' do
    it 'tells administrators whether the setup opens, and nothing to agents' do
      admin
      agent

      get '/api/v1/profile', headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body['accounts'].first['crm_setup']).to eq('pending')

      account.finish_crm_setup!('skipped', admin)
      get '/api/v1/profile', headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body['accounts'].first['crm_setup']).to eq('skipped')

      get '/api/v1/profile', headers: agent.create_new_auth_token, as: :json
      expect(response.parsed_body['accounts'].first).not_to have_key('crm_setup')
    end
  end
end
