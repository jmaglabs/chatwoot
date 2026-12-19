require 'rails_helper'

RSpec.describe 'CRM AI routers API', type: :request do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:sales) { create(:crm_ai_agent, account: account, name: 'Vendas') }
  let(:finance) { create(:crm_ai_agent, account: account, name: 'Financeiro') }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/ai_routers" }
  let(:intent) { { name: 'Boletos', agent_id: finance.id, description: 'Segunda via', examples: ['Cadê meu boleto?', ' '] } }
  let(:config) do
    { name: 'Recepção', provider: 'openai', model: 'gpt-6-luna', min_confidence: 70, context_messages: 4, fallback_agent_id: sales.id,
      switch_message: 'Um momento.', intents: [intent] }
  end

  before { create(:crm_ai_provider_key, account: account) }

  def call(verb, url = path, user: admin, **params)
    public_send(verb, url, params: params.presence, headers: user.create_new_auth_token, as: :json)
  end

  def payload
    response.parsed_body['payload']
  end

  def message
    response.parsed_body['message']
  end

  it 'creates, lists and deletes a router' do
    call(:post, **config)
    expect(response).to have_http_status(:created)
    expect(payload).to include('name' => 'Recepção', 'enabled' => false, 'min_confidence' => 70, 'context_messages' => 4, 'provider_ready' => true,
                               'fallback_agent_name' => 'Vendas', 'switch_message' => 'Um momento.', 'inboxes' => [])
    expect(payload['intents'])
      .to match([include('name' => 'Boletos', 'agent_id' => finance.id, 'agent_name' => 'Financeiro', 'examples' => ['Cadê meu boleto?'])])

    call(:get)
    expect(payload.pluck('name')).to eq(['Recepção'])
    call(:delete, "#{path}/#{payload.first['id']}")
    expect(response).to have_http_status(:no_content)
    expect(CrmAiRouter.count).to eq(0)
  end

  it 'changes only what comes, and the list of intents as a whole' do
    call(:post, **config)
    url = "#{path}/#{payload['id']}"
    old = payload['intents'].first['id']

    call(:patch, url, enabled: true)
    expect(payload).to include('enabled' => true, 'name' => 'Recepção')
    expect(payload['intents'].pluck('id')).to eq([old])

    call(:patch, url, intents: [{ name: 'Compras', agent_id: sales.id, description: 'Quer comprar' }, intent.merge(id: old, name: 'Pagar')])
    expect(payload['intents'].pluck('name')).to eq(%w[Compras Pagar])
    expect(payload['intents'].last['id']).to eq(old)
  end

  it 'lets an intent take the name of one that leaves' do
    call(:post, **config)

    call(:patch, "#{path}/#{payload['id']}", intents: [intent.merge(description: 'Outra')])

    expect(payload['intents'].pluck('name', 'description')).to eq([%w[Boletos Outra]])
    expect(CrmAiRouterIntent.count).to eq(1)
  end

  it 'explains what is missing to turn it on, and keeps it as it was' do
    call(:post, **config)
    id = payload['id']

    call(:patch, "#{path}/#{id}", enabled: true, intents: [])
    expect(response).to have_http_status(:unprocessable_entity)
    expect(message).to include(CrmAiRouter.error_text(:intents_blank))
    expect(CrmAiRouter.find(id)).to have_attributes(enabled: false, intents: be_present)

    call(:patch, "#{path}/#{id}", intents: 'x')
    expect(CrmAiRouter.find(id).intents).to be_present
  end

  it 'keeps the destination stage of an intent, and only of this account' do
    stage = create(:crm_funnel, :with_stages, account: account, name: 'Cobrança').stages.second
    call(:post, **config, intents: [intent.merge(stage_id: stage.id)])
    expect(payload['intents'].first).to include('stage_id' => stage.id, 'stage_name' => 'Cobrança › Em andamento')

    call(:patch, "#{path}/#{payload['id']}", intents: [intent.merge(id: payload['intents'].first['id'], stage_id: nil)])
    expect(payload['intents'].first).to include('stage_id' => nil, 'stage_name' => nil)

    foreign = create(:crm_funnel, :with_stages).stages.first
    call(:post, **config, intents: [intent.merge(stage_id: foreign.id)])
    expect(message).to eq(CrmAiRouter.error_text(:intent_stage_invalid))
  end

  it 'says what is wrong in an intent' do
    call(:post, **config, intents: [intent.merge(description: '')])

    expect(response).to have_http_status(:unprocessable_entity)
    expect(message).to eq(CrmAiRouter.error_text(:intent_description_blank))
  end

  it 'gives back to the team what waits when it is turned off' do
    call(:post, **config, enabled: true)
    router = CrmAiRouter.find(payload['id'])
    router.crm_ai_router_inboxes.create!(inbox: create(:inbox, account: account))

    expect { call(:patch, "#{path}/#{router.id}", enabled: false) }.to have_enqueued_job(Inboxes::ReleaseBotConversationsJob)
  end

  describe 'test of a sentence' do
    let(:client) { instance_double(Crm::Ai::Client) }

    before do
      allow(Crm::Ai::Client).to receive(:new).and_return(client)
      allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: '{"intent": 1, "confidence": 0.9}', usage: nil))
    end

    it 'uses what is on the screen, without saving it' do
      expect { call(:post, "#{path}/test", **config, message: 'Cadê meu boleto?') }.not_to change(CrmAiRouter, :count)
      expect(payload).to include('intent' => 'Boletos', 'confidence' => 90, 'reason' => 'chosen', 'agent_name' => 'Financeiro', 'stage_name' => nil)

      call(:post, **config)
      id = payload['id']
      call(:post, "#{path}/test", id: id, intents: [intent.merge(name: 'Outro')], message: 'Oi')
      expect(payload).to include('intent' => 'Outro')
      expect(CrmAiRouter.find(id).intents.pluck(:name)).to eq(['Boletos'])
    end

    it 'refuses an empty sentence, a router without intents and wrong settings before any call' do
      call(:post, "#{path}/test", **config, message: ' ')
      expect(message).to eq(CrmAiRouter.error_text(:test_message_blank))
      call(:post, "#{path}/test", **config, intents: [], message: 'Oi')
      expect(message).to eq(CrmAiRouter.error_text(:intents_blank))
      call(:post, "#{path}/test", **config, model: '', message: 'Oi')
      expect(message).to eq(CrmAiRouter.error_text(:model_blank))
      expect(client).not_to have_received(:chat)
    end
  end

  it 'keeps accounts apart and is only for administrators' do
    foreign = create(:crm_ai_router, agent: create(:crm_ai_agent))
    call(:get)
    expect(payload).to eq([])
    call(:get, "#{path}/#{foreign.id}")
    expect(response).to have_http_status(:not_found)
    call(:post, "#{path}/test", id: foreign.id, message: 'Oi')
    expect(response).to have_http_status(:not_found)
    call(:post, **config, intents: [intent.merge(agent_id: foreign.intents.first.crm_ai_agent_id)])
    expect(message).to eq(CrmAiRouter.error_text(:intent_agent_invalid))

    member = create(:user, account: account, role: :agent)
    [[:get, path], [:post, path], [:post, "#{path}/test"]].each do |verb, url|
      call(verb, url, user: member)
      expect(response).to have_http_status(:unauthorized)
    end
  end

  it 'is closed while the module is off in the account' do
    allow(AccountModules).to receive(:enabled?).and_call_original
    allow(AccountModules).to receive(:enabled?).with(account, 'ai_agents').and_return(false)

    call(:get)

    expect(response).not_to have_http_status(:ok)
  end
end
