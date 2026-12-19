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
    item = create(:crm_knowledge_item, account: account)
    params = { name: 'Luna', role: 'triage', **choice, routing_description: 'Recebe todo cliente', instructions: 'Seja breve.',
               knowledge_scope: 'selected', knowledge_item_ids: [item.id], inbox_ids: [inbox.id],
               capabilities: %w[handoff move_card], handoff_team_id: team.id, handoff_assignee_id: agent_user.id,
               handoff_message: 'Um momento.', max_replies_per_conversation: 10 }
    post path, params: params, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:created)
    body = response.parsed_body['payload']
    expect(body).to include('name' => 'Luna', 'role' => 'triage', 'routing_description' => 'Recebe todo cliente',
                            'inbox_ids' => [inbox.id], 'handoff_team_id' => team.id,
                            'handoff_assignee_id' => agent_user.id, 'max_replies_per_conversation' => 10,
                            'knowledge_scope' => 'selected', 'knowledge_item_ids' => [item.id], 'knowledge_file_ids' => [],
                            'capabilities' => %w[handoff move_card])
    expect(body['inboxes'].first).to include('id' => inbox.id, 'channel_type' => inbox.channel_type)
    id = body['id']

    get path, headers: admin.create_new_auth_token
    expect(response.parsed_body['payload'].pluck('id')).to eq([id])
    expect(response.parsed_body['meta']).to include('knowledge_scopes' => %w[all selected],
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
    post path, params: { name: '', knowledge_scope: 'selected' }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body['message']).to include(I18n.t('crm_ai_agents.errors.name_blank'))
    expect(response.parsed_body['attributes']).to include('name', 'knowledge_item_ids')
  end

  it 'refuses articles and files of another account' do
    [{ knowledge_item_ids: [create(:crm_knowledge_item, account: other_account).id] },
     { knowledge_file_ids: [create(:crm_knowledge_file, account: other_account).id] }].each do |choice_of_other|
      post path, params: { name: 'X', **choice, knowledge_scope: 'selected', **choice_of_other }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['message']).to eq(I18n.t('crm_ai_agents.errors.knowledge_choice_invalid'))
    end
    expect(CrmAiAgent.count).to eq(0)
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

  describe 'switch, draft, versions and test' do
    let(:agent) { create(:crm_ai_agent, account: account, instructions: 'Antigas') }
    let(:agent_path) { "#{path}/#{agent.id}" }
    let(:headers) { admin.create_new_auth_token }

    def payload
      response.parsed_body['payload']
    end

    it 'creates agents on unless told otherwise and turns them on and off' do
      post path, params: { name: 'Luna', **choice }, headers: headers, as: :json
      expect(payload).to include('enabled' => true, 'published_version' => 1, 'has_draft' => false)

      post path, params: { name: 'Nina', enabled: false, **choice }, headers: headers, as: :json
      expect(payload).to include('enabled' => false)

      patch "#{path}/#{payload['id']}", params: { enabled: true }, headers: headers, as: :json
      expect(payload).to include('enabled' => true, 'published_version' => 1)
    end

    it 'releases the waiting conversations when the screen turns the agent off, and only then' do
      job = Crm::AiAgents::TurnedOffJob
      expect { patch agent_path, params: { enabled: false }, headers: headers, as: :json }.to have_enqueued_job(job).with(agent).once
      expect(payload).to include('enabled' => false)

      expect { patch agent_path, params: { enabled: false, instructions: 'Novas' }, headers: headers, as: :json }.not_to have_enqueued_job(job)
      expect { patch agent_path, params: { enabled: true }, headers: headers, as: :json }.not_to have_enqueued_job(job)
      expect { patch agent_path, params: { instructions: 'Outras' }, headers: headers, as: :json }.not_to have_enqueued_job(job)
    end

    it 'saves, discards and publishes a draft' do
      put "#{agent_path}/draft", params: { instructions: 'Novas' }, headers: headers, as: :json
      expect(payload).to include('instructions' => 'Antigas', 'has_draft' => true)
      expect(payload['draft']).to include('saved_by' => admin.name, 'outdated' => false)
      expect(payload['draft']['config']).to include('instructions' => 'Novas', 'name' => agent.name)

      delete "#{agent_path}/draft", headers: headers, as: :json
      expect(payload).to include('has_draft' => false)

      put "#{agent_path}/draft", params: { instructions: 'Novas' }, headers: headers, as: :json
      post "#{agent_path}/publish", headers: headers, as: :json
      expect(payload).to include('instructions' => 'Novas', 'has_draft' => false, 'published_version' => 2)
    end

    it 'says when the published version changed after the draft' do
      put "#{agent_path}/draft", params: { instructions: 'Novas' }, headers: headers, as: :json
      patch agent_path, params: { name: 'Outro nome' }, headers: headers, as: :json

      expect(payload['draft']).to include('outdated' => true)
    end

    it 'lists the versions and restores one' do
      patch agent_path, params: { instructions: 'Novas' }, headers: headers, as: :json

      get "#{agent_path}/versions", headers: headers
      expect(payload.map { |item| item.slice('number', 'source', 'current', 'changed_fields', 'user_name') }).to eq(
        [{ 'number' => 2, 'source' => 'edited', 'current' => true, 'changed_fields' => ['instructions'], 'user_name' => admin.name },
         { 'number' => 1, 'source' => 'initial', 'current' => false, 'changed_fields' => [], 'user_name' => nil }]
      )
      first = payload.last['id']

      get "#{agent_path}/versions/#{first}", headers: headers
      expect(payload['config']).to include('instructions' => 'Antigas')

      post "#{agent_path}/versions/#{first}/restore", headers: headers, as: :json
      expect(response.parsed_body).to eq('number' => 3, 'missing_fields' => [])
      expect(agent.reload.instructions).to eq('Antigas')
    end

    it 'tests the form without saving or sending anything' do
      client = instance_double(Crm::Ai::Client)
      usage = create(:crm_ai_usage, account: account, feature: 'test')
      allow(Crm::Ai::Client).to receive(:new).and_return(client)
      allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: 'Oi!', usage: usage))

      post "#{agent_path}/test", params: { messages: [{ role: 'user', content: 'Olá' }], config: { instructions: 'Do teste' } },
                                 headers: headers, as: :json
      expect(payload).to include('reply' => 'Oi!', 'agent_id' => agent.id)
      expect(client).to have_received(:chat).with(hash_including(system: include('Do teste')))
      expect(agent.reload.instructions).to eq('Antigas')
      expect(Message.count).to eq(0)

      post "#{agent_path}/test", params: { messages: [] }, headers: headers, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['message']).to eq(I18n.t('crm_ai_agents.errors.test_message_blank'))
    end

    it 'reads an audio and a photo for the test, with the options of the form' do
      transcriber = instance_double(Crm::Ai::Transcriber)
      usage = create(:crm_ai_usage, account: account, feature: 'test')
      allow(Crm::Ai::Transcriber).to receive(:new).and_return(transcriber)
      allow(transcriber).to receive(:call).and_return(Crm::Ai::Result.success(content: 'Quero um orçamento.', usage: usage))
      audio = fixture_file_upload('audio/tone.ogg', 'audio/ogg')
      photo = fixture_file_upload(Rails.root.join('spec/assets/avatar.png'), 'image/png')

      post "#{agent_path}/test_media", params: { file: audio, config: { hear_audio: 'true' } }, headers: headers
      expect(payload).to include('kind' => 'audio', 'text' => 'Quero um orçamento.')

      post "#{agent_path}/test_media", params: { file: photo, config: { hear_audio: 'true' } }, headers: headers
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['message']).to eq(I18n.t('crm_ai_agents.errors.test_media_off'))

      post "#{agent_path}/test_media", params: { file: photo, config: { see_images: 'true' } }, headers: headers
      expect(payload).to include('kind' => 'photo', 'photo' => be_present)
      expect(agent.reload).to have_attributes(hear_audio: false, see_images: false)

      post "#{agent_path}/test", params: { messages: [{ role: 'user', content: '', photo: 'expired' }], config: { see_images: true } },
                                 headers: headers, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['message']).to eq(I18n.t('crm_ai_agents.errors.test_photo_gone'))
    end

    it 'is closed to agents and to other accounts' do
      member = agent_user.create_new_auth_token
      foreign = create(:crm_ai_agent, account: other_account)
      Crm::AiAgents::Versions.new(foreign).publish!('instructions' => 'De outra conta')
      version = foreign.versions.first

      [[:put, 'draft'], [:delete, 'draft'], [:post, 'publish'], [:post, 'test'], [:post, 'test_media'], [:get, 'versions'],
       [:get, "versions/#{version.id}"], [:post, "versions/#{version.id}/restore"]].each do |verb, action|
        public_send(verb, "#{agent_path}/#{action}", headers: member, as: :json)
        expect(response).to have_http_status(:unauthorized), action
        public_send(verb, "#{path}/#{foreign.id}/#{action}", headers: headers, as: :json)
        expect(response).to have_http_status(:not_found), action
      end
      get "#{agent_path}/versions/#{version.id}", headers: headers
      expect(response).to have_http_status(:not_found)
    end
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
