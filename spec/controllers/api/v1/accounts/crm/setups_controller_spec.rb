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
        'assistant_providers' => [{ 'id' => 'anthropic', 'model' => 'claude-haiku-4-5' }],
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

  describe 'the assistant' do
    let(:client) { instance_double(Crm::Ai::Client) }
    let(:messages) { [{ role: 'assistant', content: 'O que a empresa faz?' }, { role: 'user', content: 'Uma padaria.' }] }

    # No call reaches a provider: the AI client is replaced.
    before do
      create(:crm_ai_provider_key, account: account, provider: 'gemini')
      allow(Crm::Ai::Client).to receive(:new).and_return(client)
    end

    it 'answers the next question' do
      allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: '{"reply":"Qual o horário?","ready":false}', usage: nil))

      post "#{path}/assistant", params: { messages: messages, provider: 'gemini' }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq('reply' => 'Qual o horário?', 'ready' => false)
    end

    it 'says why the AI did not answer' do
      allow(client).to receive(:chat).and_return(Crm::Ai::Result.blocked(:over_budget, usage: nil))

      post "#{path}/assistant", params: { messages: messages }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to eq('error' => 'failed', 'reason' => 'over_budget')
    end

    it 'refuses an interview without an answer' do
      allow(client).to receive(:chat)

      post "#{path}/assistant", params: { messages: messages.first(1) }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to eq('error' => 'invalid_messages')
      expect(client).not_to have_received(:chat)
    end

    it 'gives the proposal' do
      proposal = { facts: ['Abre às 7h.'], articles: [], agent: { name: 'Padaria', instructions: 'Você atende.', handoff_message: '' } }
      allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: proposal.to_json, usage: nil))

      post "#{path}/proposal", params: { messages: messages }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq(proposal.deep_stringify_keys)
    end

    it 'creates what the administrator reviewed, with the agent turned off' do
      post "#{path}/apply", params: { facts: ['Abre às 7h.'], articles: [{ title: 'Preços', content: 'Pão: R$ 1' }],
                                      agent: { name: 'Padaria', instructions: 'Você atende.', enabled: true }, provider: 'gemini' },
                            headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:created)
      created = CrmAiAgent.find(response.parsed_body['agent_id'])
      expect(created).to have_attributes(account_id: account.id, enabled: false, provider: 'gemini', model: 'gemini-3.5-flash-lite')
      expect(response.parsed_body).to include('facts_count' => 1, 'articles_count' => 1)
      expect(account.reload.crm_setup_status).to eq('not_needed')
    end

    it 'answers a readable error and saves nothing' do
      post "#{path}/apply", params: { facts: ['Abre às 7h.'], articles: [], agent: { name: '' }, provider: 'gemini' },
                            headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['message']).to be_present
      expect([CrmCompanyMemory.count, CrmAiAgent.count]).to eq([0, 0])
    end

    it 'is for administrators only' do
      allow(client).to receive(:chat)

      post "#{path}/assistant", params: { messages: messages }, headers: agent.create_new_auth_token, as: :json
      post "#{path}/apply", params: { facts: ['Abre às 7h.'], agent: { name: 'X' } }, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(client).not_to have_received(:chat)
      expect(CrmCompanyMemory.count).to eq(0)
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
