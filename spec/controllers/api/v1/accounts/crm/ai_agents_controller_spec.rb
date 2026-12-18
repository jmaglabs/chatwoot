require 'rails_helper'

RSpec.describe 'CRM AI agents API', type: :request do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent_user) { create(:user, account: account, role: :agent) }
  let(:other_account) { create(:account) }
  let(:other_admin) { create(:user, account: other_account, role: :administrator) }
  let(:inbox) { create(:inbox, account: account) }
  let(:team) { create(:team, account: account) }
  let(:choice) { { provider: 'openai', model: 'gpt-6-luna' } }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/ai_agents" }

  before { create(:crm_ai_provider_key, account: account) }

  it 'creates and lists an agent with its inboxes' do
    params = { name: 'Luna', role: 'triage', **choice, routing_description: 'Recebe todo cliente', instructions: 'Seja breve.',
               knowledge: 'FAQ', inbox_ids: [inbox.id],
               capabilities: %w[handoff move_card], handoff_team_id: team.id, handoff_assignee_id: agent_user.id,
               handoff_message: 'Um momento.', max_replies_per_conversation: 10 }
    post path, params: params, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:created)
    body = response.parsed_body['payload']
    expect(body).to include('name' => 'Luna', 'role' => 'triage', 'routing_description' => 'Recebe todo cliente',
                            'inbox_ids' => [inbox.id], 'handoff_team_id' => team.id,
                            'handoff_assignee_id' => agent_user.id, 'max_replies_per_conversation' => 10,
                            'capabilities' => %w[handoff move_card])
    expect(body['inboxes'].first).to include('id' => inbox.id, 'channel_type' => inbox.channel_type)
    id = body['id']

    get path, headers: admin.create_new_auth_token
    expect(response.parsed_body['payload'].pluck('id')).to eq([id])
    expect(response.parsed_body['meta']).to include('max_knowledge' => 30_000,
                                                    'active_capabilities' => %w[handoff move_card
                                                                                open_case schedule_followup])
  end

  it 'saves the provider and model of the agent, only of a provider with a key in the account' do
    create(:crm_ai_provider_key, account: other_account, provider: 'anthropic')
    params = { name: 'Luna', provider: 'anthropic', model: 'claude-haiku-4-5' }

    post path, params: params, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body['message']).to eq(I18n.t('crm_ai_agents.errors.provider_without_key'))

    create(:crm_ai_provider_key, account: account, provider: 'anthropic')
    post path, params: params, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:created)
    expect(response.parsed_body['payload']).to include('provider' => 'anthropic', 'model' => 'claude-haiku-4-5', 'provider_ready' => true)
    agent_path = "#{path}/#{response.parsed_body['payload']['id']}"

    patch agent_path, params: { provider: 'openai' }, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body['message']).to eq(I18n.t('crm_ai_agents.errors.model_of_other_provider'))

    patch agent_path, params: { provider: 'openai', model: 'gpt-6-sol' }, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['payload']).to include('provider' => 'openai', 'model' => 'gpt-6-sol')
  end

  it 'requires a provider and a model in a new agent' do
    post path, params: { name: 'Luna' }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body['message']).to include(I18n.t('crm_ai_agents.errors.provider_blank'))
    expect(response.parsed_body['attributes']).to include('provider', 'model')
  end

  it 'saves the rest of an agent whose provider key was removed, and says so' do
    agent = create(:crm_ai_agent, account: account)
    CrmAiProviderKey.where(account: account).destroy_all

    patch "#{path}/#{agent.id}", params: { name: 'Luna', provider: 'openai', model: 'gpt-6-luna' },
                                 headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['payload']).to include('name' => 'Luna', 'provider' => 'openai', 'provider_ready' => false)
  end

  it 'updates the inboxes and deletes the agent' do
    agent = create(:crm_ai_agent, account: account)
    agent.crm_ai_agent_inboxes.create!(inbox: inbox)

    patch "#{path}/#{agent.id}", params: { name: 'Luna 2', inbox_ids: [] }, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['payload']).to include('name' => 'Luna 2', 'inbox_ids' => [])

    delete "#{path}/#{agent.id}", headers: admin.create_new_auth_token
    expect(response).to have_http_status(:no_content)
    expect(CrmAiAgent.exists?(agent.id)).to be(false)
  end

  it 'rejects invalid data with a readable message' do
    post path, params: { name: '', knowledge: 'a' * 30_001 }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body['message']).to include(I18n.t('crm_ai_agents.errors.name_blank'))
    expect(response.parsed_body['attributes']).to include('name', 'knowledge')
  end

  it 'refuses inboxes, teams and agents of another account' do
    foreign_inbox = create(:inbox, account: other_account)
    post path, params: { name: 'X', **choice, inbox_ids: [foreign_inbox.id] }, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unprocessable_entity)
    expect(CrmAiAgent.count).to eq(0)

    foreign_team = create(:team, account: other_account)
    post path, params: { name: 'X', **choice, handoff_team_id: foreign_team.id }, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unprocessable_entity)

    post path, params: { name: 'X', **choice, handoff_assignee_id: other_admin.id }, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unprocessable_entity)
  end

  it 'refuses an inbox that uses an external bot (one mode per inbox)' do
    AgentBotInbox.create!(inbox: inbox, agent_bot: create(:agent_bot, account: account))
    post path, params: { name: 'Y', **choice, inbox_ids: [inbox.id] }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body['message']).to include('Agent Bot')
    expect(CrmAiAgent.count).to eq(0)
  end

  it 'allows several agents in an inbox but only one triage agent' do
    create(:crm_ai_agent, account: account, role: 'triage').crm_ai_agent_inboxes.create!(inbox: inbox)
    post path, params: { name: 'Y', **choice, inbox_ids: [inbox.id] }, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:created)
    post path, params: { name: 'Z', **choice, role: 'triage', inbox_ids: [inbox.id] }, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body['message']).to eq(I18n.t('crm_ai_agents.errors.triage_taken'))
    expect(CrmAiAgent.where(name: 'Z')).to be_empty
  end

  it 'sets and replaces the agents an agent can pass the conversation to' do
    triage = create(:crm_ai_agent, account: account, role: 'triage')
    finance = create(:crm_ai_agent, account: account, name: 'Financeiro')
    sales = create(:crm_ai_agent, account: account, name: 'Vendas')

    patch "#{path}/#{triage.id}", params: { route_agent_ids: [finance.id, sales.id] }, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['payload']['route_agent_ids']).to eq([finance.id, sales.id])
    expect(response.parsed_body['payload']['routes'].pluck('name')).to eq(%w[Financeiro Vendas])

    patch "#{path}/#{triage.id}", params: { route_agent_ids: [sales.id] }, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['payload']['route_agent_ids']).to eq([sales.id])

    [triage.id, create(:crm_ai_agent).id].each do |bad|
      patch "#{path}/#{triage.id}", params: { route_agent_ids: [bad] }, headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['message']).to eq(I18n.t('crm_ai_agents.errors.route_invalid'))
    end
    expect(triage.reload.route_target_ids).to eq([sales.id])
  end

  it 'keeps accounts apart and is only for administrators' do
    agent = create(:crm_ai_agent, account: account)

    get path, headers: agent_user.create_new_auth_token
    expect(response).to have_http_status(:unauthorized)
    post path, params: { name: 'X' }, headers: agent_user.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)

    get "/api/v1/accounts/#{other_account.id}/crm/ai_agents/#{agent.id}", headers: other_admin.create_new_auth_token
    expect(response).to have_http_status(:not_found)
    get "#{path}/#{agent.id}", headers: other_admin.create_new_auth_token
    expect(response).to have_http_status(:unauthorized)
  end

  it 'hides the agent sender bots from the bot screens' do
    agent = create(:crm_ai_agent, account: account)
    bot = create(:agent_bot, account: account)

    get "/api/v1/accounts/#{account.id}/agent_bots", headers: admin.create_new_auth_token
    expect(response.parsed_body.pluck('id')).to include(bot.id)
    expect(response.parsed_body.pluck('id')).not_to include(agent.agent_bot_id)

    get "/api/v1/accounts/#{account.id}/agent_bots/#{agent.agent_bot_id}", headers: admin.create_new_auth_token
    expect(response).to have_http_status(:not_found)
  end
end
