require 'rails_helper'

RSpec.describe 'CRM AI agent store API', type: :request do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:attendant) { create(:user, account: account, role: :agent) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/ai_agent_store" }
  let(:client) { instance_double(Crm::Ai::Client) }

  def answer(content)
    allow(Crm::Ai::Client).to receive(:new).and_return(client)
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: content, tool_calls: [], usage: nil))
  end

  def hire(key, user: admin)
    post "#{path}/hire", params: { key: key }, headers: user.create_new_auth_token, as: :json
  end

  describe 'GET /crm/ai_agent_store' do
    it 'lists the templates with their texts, none hired' do
      create(:crm_ai_provider_key, account: account, provider: 'anthropic')

      get path, headers: admin.create_new_auth_token

      expect(response).to have_http_status(:ok)
      templates = response.parsed_body['templates']
      expect(templates.pluck('key')).to eq(%w[writer copywriter designer traffic social seller])
      expect(templates.pluck('area').tally).to eq('marketing' => 5, 'sales' => 1)
      expect(templates).to all(include('agent' => nil))
      expect(templates).to all(satisfy { |template| template['skills'].size == 4 && template['name'].present? })
      expect(response.parsed_body['assistant_providers']).to eq([{ 'id' => 'anthropic', 'model' => 'claude-haiku-4-5' }])
    end

    it 'has every text of every template in both languages' do
      %i[en pt_BR].product(Crm::AiAgents::Store::TEMPLATES.keys, %i[name tagline note example skills instructions handoff_message])
                  .each do |locale, key, field|
        value = I18n.t("crm_ai_store.templates.#{key}.#{field}", locale: locale)

        expect(value.to_s).not_to include('translation missing', 'Translation missing')
      end
    end

    it 'is not for an attendant without the permission' do
      get path, headers: attendant.create_new_auth_token

      expect(response).to have_http_status(:unauthorized)
    end

    it 'is closed when the AI agents module is off' do
      account.disable_features!('ai_agents')

      get path, headers: admin.create_new_auth_token

      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'POST hire' do
    it 'creates the agent turned off, in no inbox and with no action, without calling any AI', :aggregate_failures do
      create(:crm_ai_provider_key, account: account, provider: 'anthropic')
      allow(Crm::Ai::Client).to receive(:new)

      hire('seller')

      expect(response).to have_http_status(:created)
      agent = CrmAiAgent.find_by!(account: account, store_key: 'seller')
      expect(agent).to have_attributes(enabled: false, capabilities: ['handoff'], provider: 'anthropic', action_autonomy: 'ask',
                                       media_creation: 'off', tool_choices: [], consult_agent_ids: [])
      expect(agent.instructions).to be_present
      expect(agent.inboxes).to be_empty
      expect(agent.versions.count).to eq(1)
      expect(Crm::Ai::Client).not_to have_received(:new)
      hired = response.parsed_body['templates'].find { |template| template['key'] == 'seller' }
      expect(hired['agent']).to eq('id' => agent.id, 'name' => agent.name, 'enabled' => false)
    end

    it 'gives the same agent when hired twice, and another after it is deleted' do
      create(:crm_ai_provider_key, account: account, provider: 'anthropic')
      2.times { hire('writer') }

      expect(CrmAiAgent.where(account: account).count).to eq(1)
      first = CrmAiAgent.find_by!(account: account)
      first.destroy!
      hire('writer')

      expect(CrmAiAgent.find_by!(account: account).id).not_to eq(first.id)
    end

    it 'says why it cannot hire without any key' do
      hire('designer')

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['message']).to be_present
      expect(CrmAiAgent.where(account: account)).to be_empty
    end

    it 'refuses a template that does not exist and who may not manage agents', :aggregate_failures do
      hire('astronaut')
      expect(response).to have_http_status(:not_found)

      hire('writer', user: attendant)
      expect(response).to have_http_status(:unauthorized)
      expect(CrmAiAgent.where(account: account)).to be_empty
    end
  end

  describe 'the interview' do
    let(:messages) { [{ role: 'assistant', content: 'Que trabalho?' }, { role: 'user', content: 'Responder orçamentos' }] }

    before { create(:crm_ai_provider_key, account: account, provider: 'anthropic') }

    it 'asks the next question' do
      answer('{"reply":"Para quem?","ready":false}')

      post "#{path}/interview", params: { messages: messages }, headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body).to eq('reply' => 'Para quem?', 'ready' => false)
    end

    it 'proposes an agent and saves nothing' do
      answer('{"name":"Orçamentos","description":"Monta orçamentos.","instructions":"Você monta orçamentos.","handoff_message":""}')

      post "#{path}/proposal", params: { messages: messages }, headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body).to eq('name' => 'Orçamentos', 'description' => 'Monta orçamentos.',
                                         'instructions' => 'Você monta orçamentos.', 'handoff_message' => '')
      expect(CrmAiAgent.where(account: account)).to be_empty
    end

    it 'says when the answer is not an agent' do
      answer('não sei')

      post "#{path}/proposal", params: { messages: messages }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['reason']).to eq('invalid_answer')
    end

    it 'refuses a conversation without an answer' do
      post "#{path}/interview", params: { messages: [] }, headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body).to eq('error' => 'invalid_messages')
    end

    it 'creates the reviewed agent turned off' do
      post "#{path}/create_agent", params: { name: 'Orçamentos', description: 'Monta orçamentos.', instructions: 'Você monta.',
                                             provider: 'anthropic' },
                                   headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:created)
      agent = CrmAiAgent.find(response.parsed_body['agent_id'])
      expect(agent).to have_attributes(account_id: account.id, name: 'Orçamentos', routing_description: 'Monta orçamentos.',
                                       enabled: false, store_key: nil, provider: 'anthropic')
    end

    it 'says why an agent cannot be created' do
      post "#{path}/create_agent", params: { name: '' }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['message']).to be_present
    end
  end

  describe 'POST /crm/ai_agents/:id/ask' do
    let(:writer) { create(:crm_ai_agent, account: account, name: 'Redator', instructions: 'Escreva curto.', enabled: false) }
    let(:ask_path) { "/api/v1/accounts/#{account.id}/crm/ai_agents/#{writer.id}/ask" }

    def ask(messages, user: admin, to: ask_path)
      post to, params: { messages: messages }, headers: user.create_new_auth_token, as: :json
    end

    it 'answers the request without tools, sending and saving nothing', :aggregate_failures do
      answer('Aqui está o texto.')
      create(:crm_company_memory, account: account, content: 'Aberto das 9h às 18h.')

      expect { ask([{ role: 'user', content: 'Escreva um aviso de horário' }]) }.not_to change(Message, :count)

      expect(response.parsed_body).to eq('reply' => 'Aqui está o texto.')
      expect(Crm::Ai::Client).to have_received(:new).with(account: account, feature: 'agent_work', source: writer, agent: writer)
      expect(client).to have_received(:chat) do |arguments|
        expect(arguments.keys).to contain_exactly(:messages, :system, :temperature, :max_tokens)
        expect(arguments[:messages]).to eq([{ role: 'user', content: 'Escreva um aviso de horário' }])
        expect(arguments[:system]).to include('Escreva curto.', 'Aberto das 9h às 18h.', 'Redator')
      end
    end

    it 'keeps only the last requests of a long conversation' do
      answer('ok')
      messages = Array.new(15) { |index| [{ role: 'user', content: "p#{index}" }, { role: 'assistant', content: "r#{index}" }] }.flatten

      ask(messages + [{ role: 'user', content: 'último' }])

      expect(client).to have_received(:chat) do |arguments|
        expect(arguments[:messages].size).to eq(19)
        expect(arguments[:messages].first[:role]).to eq('user')
        expect(arguments[:messages].last[:content]).to eq('último')
      end
    end

    it 'says why the AI did not answer' do
      allow(Crm::Ai::Client).to receive(:new).and_return(client)
      allow(client).to receive(:chat).and_return(Crm::Ai::Result.blocked(:over_budget, usage: nil))

      ask([{ role: 'user', content: 'oi' }])

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['reason']).to eq('over_budget')
    end

    it 'refuses a bad conversation, another account and who may not manage agents', :aggregate_failures do
      ask([{ role: 'system', content: 'x' }])
      expect(response.parsed_body).to eq('error' => 'invalid_messages')

      stranger = create(:crm_ai_agent)
      ask([{ role: 'user', content: 'x' }], to: "/api/v1/accounts/#{account.id}/crm/ai_agents/#{stranger.id}/ask")
      expect(response).to have_http_status(:not_found)

      ask([{ role: 'user', content: 'x' }], user: attendant)
      expect(response).to have_http_status(:unauthorized)
    end
  end
end
