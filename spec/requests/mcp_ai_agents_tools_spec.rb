require 'rails_helper'

RSpec.describe 'MCP tools that configure the AI agents', type: :request do
  include McpAiAccessHelpers
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }
  let(:access) { create(:crm_ai_mcp_access, account: account, can_test: true, can_publish: true) }
  let(:inbox) { create(:inbox, account: account, name: 'WhatsApp Loja') }
  let(:agent) { create(:crm_ai_agent, account: account, name: 'Luna', instructions: 'Publicadas') }
  let(:foreign) { create(:crm_ai_agent, instructions: 'Da outra conta') }

  before { create(:crm_ai_provider_key, account: account) }

  def read(id = agent.id)
    data(call_tool('get_ai_agent', agent_id: id))
  end

  def save(revision:, **changes)
    call_tool('save_ai_agent_draft', agent_id: agent.id, revision: revision, **changes)
  end

  describe 'reading' do
    it 'shows what is published, the draft and what changes between them' do
      CrmAiAgentInbox.create!(crm_ai_agent: agent, inbox: inbox)
      expect(read).to include('name' => 'Luna', 'has_draft' => false, 'draft' => nil, 'draft_changes' => [],
                              'inboxes' => [{ 'id' => inbox.id, 'name' => 'WhatsApp Loja', 'ai_reply_limit' => 20 }])

      Crm::AiAgents::Versions.new(agent, user: access.created_by).save_draft!('instructions' => 'Rascunho')
      payload = read

      expect(payload['published']).to include('instructions' => 'Publicadas')
      expect(payload['draft']).to include('instructions' => 'Rascunho', 'knowledge_scope' => 'all')
      expect(payload).to include('draft_changes' => ['instructions'], 'draft_saved_by' => access.created_by.name, 'draft_outdated' => false)
      expect(data(call_tool('list_ai_agents'))['agents']).to match([include('id' => agent.id, 'has_draft' => true)])
    end

    it 'lists what can be chosen, without anything of the key or of other accounts' do
      create(:crm_ai_provider_key, account: foreign.account, provider: 'anthropic')
      create(:team, account: foreign.account, name: 'equipe alheia')
      team = create(:team, account: account, name: 'vendas')
      CrmAiAgentInbox.create!(crm_ai_agent: agent, inbox: inbox)
      account.disable_features!('support_cases')

      options = data(call_tool('list_options'))

      expect(options['providers'].select { |provider| provider['has_key'] }.pluck('provider')).to eq(['openai'])
      expect(options['providers']).to match([hash_including('takes_audio' => true, 'models' => be_present),
                                             hash_including('takes_audio' => false), hash_including('takes_audio' => true),
                                             hash_including('provider' => 'openrouter', 'has_key' => false, 'models' => [])])
      expect(options['teams']).to eq([{ 'id' => team.id, 'name' => 'vendas' }])
      expect(options['inboxes']).to eq([{ 'id' => inbox.id, 'name' => 'WhatsApp Loja', 'channel_type' => 'Channel::WebWidget', 'ai_reply_limit' => 20,
                                          'ai_agent_ids' => [agent.id], 'ai_router_id' => nil }])
      expect(options['capabilities'].find { |item| item['capability'] == 'open_case' }['works']).to be(false)
      expect(options['limits']).to include('instructions' => CrmAiAgent::MAX_INSTRUCTIONS, 'article_content' => 4000)
      key = CrmAiProviderKey.find_by(account: account)
      expect(response.body).not_to include(key.api_key, 'email', access.created_by.email)
    end

    it 'lists the OpenRouter models once the account has its one key, never the key' do
      create(:crm_ai_voice_key, account: account, provider: 'openrouter', api_key: 'fixture-openrouter-key')
      stub_openrouter_models(openrouter_model('acme/luna-mini'), openrouter_model('acme/sol'))

      openrouter = data(call_tool('list_options'))['providers'].find { |provider| provider['provider'] == 'openrouter' }

      expect(openrouter).to include('has_key' => true, 'models' => %w[acme/luna-mini acme/sol], 'takes_audio' => true)
      expect(response.body).not_to include('fixture-openrouter-key')
    end

    it 'shows the routers and which inboxes they answer, only to read' do
      create(:crm_ai_router, agent: foreign)
      CrmAiAgentInbox.create!(crm_ai_agent: agent, inbox: inbox)
      router = create(:crm_ai_router, agent: agent, name: 'Recepção', fallback_agent: agent)
      router.crm_ai_router_inboxes.create!(inbox: inbox)

      options = data(call_tool('list_options'))

      expect(options['routers']).to eq([{ 'id' => router.id, 'name' => 'Recepção', 'on' => false, 'fallback_agent_id' => agent.id,
                                          'subjects' => [{ 'name' => 'Financeiro', 'agent_id' => agent.id }] }])
      expect(options['inboxes'].first).to include('ai_agent_ids' => [], 'ai_router_id' => router.id)
    end

    it 'never reads another account' do
      run = create(:crm_knowledge_item, account: foreign.account)
      Crm::AiAgents::Versions.new(foreign).record('created')
      answers = [['get_ai_agent', { agent_id: foreign.id }], ['list_ai_agent_versions', { agent_id: foreign.id }],
                 ['get_ai_agent_version', { agent_id: foreign.id, number: 1 }], ['list_ai_runs', { agent_id: foreign.id }],
                 ['save_ai_agent_draft', { agent_id: foreign.id, revision: Crm::AiAgents::Versions.revision(foreign), name: 'x' }],
                 ['publish_ai_agent_draft', { agent_id: foreign.id, revision: Crm::AiAgents::Versions.revision(foreign) }],
                 ['test_ai_agent_draft', { agent_id: foreign.id, messages: [{ role: 'user', content: 'Oi' }] }],
                 ['get_knowledge_article', { article_id: run.id }],
                 ['update_knowledge_article', { article_id: run.id, revision: 'x', title: 'x' }]]

      answers.each { |name, arguments| expect(refusal(call_tool(name, arguments))).to include('not found in this account') }
      expect(data(call_tool('list_ai_agents'))['agents']).to eq([])
      expect(data(call_tool('list_knowledge_articles'))['articles']).to eq([])
      expect(foreign.reload.draft).to be_nil
    end
  end

  describe 'creating' do
    it 'creates the agent turned off, with who created it in the history' do
      payload = data(call_tool('create_ai_agent', name: 'Vendas', provider: 'openai', model: 'gpt-6-luna', instructions: 'Seja breve.',
                                                  capabilities: ['move_card']))

      created = CrmAiAgent.find(payload['id'])
      expect(created).to have_attributes(account_id: account.id, enabled: false, instructions: 'Seja breve.')
      expect(created.inboxes).to be_empty
      expect(created.versions.first).to have_attributes(source: 'created', mcp_access: access, user: nil)
      expect(Audited::Audit.where(action: 'mcp_call').last.audited_changes).to include('agent_id' => created.id, 'agent_name' => 'Vendas')
    end

    it 'says why it was refused' do
      expect(refusal(call_tool('create_ai_agent', name: 'x', provider: 'anthropic', model: 'claude-haiku-4-5')))
        .to eq(I18n.t('crm_ai_agents.errors.provider_without_key', locale: :en))
      expect(refusal(call_tool('create_ai_agent', name: 'x'))).to eq('Missing argument: provider.')
      expect(refusal(call_tool('create_ai_agent', name: 'x', provider: 'openai'))).to be_present
      expect(refusal(call_tool('create_ai_agent', name: 'a' * 81, provider: 'openai', model: 'm'))).to include('81 characters; the limit is 80')

      stub_const('Mcp::AiAgents::AgentTools::MAX_AGENTS', 0)
      expect(refusal(call_tool('create_ai_agent', name: 'x', provider: 'openai', model: 'gpt-6-luna'))).to include('already has 0')
      expect(CrmAiAgent.where(account: account)).to be_empty
    end
  end

  describe 'draft' do
    it 'changes only the draft and only the fields that were sent, and says who wrote it' do
      team = create(:team, account: account)
      first = data(save(revision: read['revision'], instructions: 'Nova regra'))
      payload = data(save(revision: first['revision'], handoff_team_id: team.id))

      expect(payload).to include('draft_changes' => %w[instructions handoff_team_id], 'draft_saved_by' => 'Claude (external AI)')
      expect(agent.reload).to have_attributes(instructions: 'Publicadas', handoff_team_id: nil, draft_mcp_access: access, draft_saved_by: nil)
      expect(agent.draft).to include('instructions' => 'Nova regra', 'handoff_team_id' => team.id)
    end

    it 'does not write what a person decides: the own knowledge text, the inboxes and the limit of answers' do
      revision = read['revision']
      { knowledge: 'Da IA', max_replies_per_conversation: 200, inbox_ids: [inbox.id] }.each do |field, value|
        expect(refusal(save(revision: revision, **{ field => value }))).to include("Unknown argument: #{field}.")
        expect(refusal(call_tool('create_ai_agent', name: 'x', provider: 'openai', model: 'gpt-6-luna', **{ field => value })))
          .to include("Unknown argument: #{field}.")
      end

      expect(agent.reload).to have_attributes(draft: nil, knowledge: nil, inboxes: [])
      expect(CrmAiAgent.where(account: account)).to eq([agent])
      expect(data(call_tool('list_options'))['limits']).not_to include('knowledge', 'max_replies_per_conversation')
    end

    it 'refuses to overwrite what a person changed after the read' do
      revision = read['revision']
      Crm::AiAgents::Versions.new(agent, user: access.created_by).save_draft!('instructions' => 'De uma pessoa')

      expect(refusal(save(revision: revision, instructions: 'Da IA'))).to include('changed after you read it')
      expect(agent.reload.draft['instructions']).to eq('De uma pessoa')
      expect(refusal(call_tool('publish_ai_agent_draft', agent_id: agent.id, revision: revision))).to include('changed after you read it')

      revision = read['revision']
      agent.update!(handoff_message: 'Publicado por uma pessoa')
      expect(refusal(save(revision: revision, instructions: 'Da IA'))).to include('changed after you read it')
    end

    it 'chooses the articles and the files the agent reads' do
      item = create(:crm_knowledge_item, account: account)
      file = create(:crm_knowledge_file, account: account, text: 'Tabela de preços')

      payload = data(save(revision: read['revision'], knowledge_scope: 'selected', knowledge_item_ids: [item.id], knowledge_file_ids: [file.id]))

      expect(payload['draft']).to include('knowledge_scope' => 'selected', 'knowledge_item_ids' => [item.id], 'knowledge_file_ids' => [file.id])
      expect(agent.reload).to have_attributes(knowledge_scope: 'all', knowledge_item_ids: [])
      payload = data(save(revision: payload['revision'], knowledge_scope: 'all'))
      expect(payload['draft_changes']).to eq([])
    end

    it 'refuses a choice that would be lost, empty, or of another account or agent' do
      item = create(:crm_knowledge_item, account: account)
      others = [create(:crm_knowledge_item), create(:crm_knowledge_item, account: account, crm_ai_agent: create(:crm_ai_agent, account: account))]

      expect(refusal(save(revision: read['revision'], knowledge_item_ids: [item.id]))).to include('Send knowledge_scope "selected" together')
      expect(refusal(call_tool('create_ai_agent', name: 'x', provider: 'openai', model: 'gpt-6-luna', knowledge_scope: 'all',
                                                  knowledge_item_ids: [item.id]))).to include('Send knowledge_scope "selected" together')
      expect(refusal(save(revision: read['revision'], knowledge_scope: 'selected')))
        .to eq(I18n.t('crm_ai_agents.errors.knowledge_choice_blank', locale: :en))
      others.each do |other|
        expect(refusal(save(revision: read['revision'], knowledge_scope: 'selected', knowledge_item_ids: [other.id])))
          .to eq(I18n.t('crm_ai_agents.errors.knowledge_choice_invalid', locale: :en))
      end
      expect(agent.reload.draft).to be_nil
    end

    it 'takes as many articles and files as the base holds, and as many agents as the account' do
      revision = read['revision']
      too_many = ->(field, size) { refusal(save(revision: revision, knowledge_scope: 'selected', **{ field => Array.new(size) { |i| i + 1 } })) }

      expect(too_many.call(:knowledge_item_ids, 150)).not_to include('can have up to')
      expect(too_many.call(:knowledge_file_ids, CrmKnowledgeItem::MAX_PER_ACCOUNT + 1)).to include('can have up to 300 items')
      expect(refusal(save(revision: revision, route_agent_ids: Array.new(101) { |i| i + 1 }))).to include('can have up to 100 items')
    end

    it 'refuses another account in the configuration' do
      team = create(:team, account: foreign.account)

      save(revision: read['revision'], handoff_team_id: team.id)
      save(revision: read['revision'], route_agent_ids: [foreign.id])

      expect(agent.reload.draft.to_h).not_to include('handoff_team_id' => team.id)
      expect(agent.draft.to_h['route_agent_ids'].to_a).to eq([])
    end

    it 'leaves the name of the external AI on the screen, also after the access is revoked' do
      save(revision: read['revision'], instructions: 'Da IA')
      access.revoke!
      admin = access.created_by
      path = "/api/v1/accounts/#{account.id}/crm/ai_agents"

      get "#{path}/#{agent.id}", headers: admin.create_new_auth_token
      expect(response.parsed_body['payload']['draft']).to include('saved_by_mcp' => 'Claude', 'saved_by' => nil)

      get path, headers: admin.create_new_auth_token
      expect(response.parsed_body['payload'].first).to include('draft_by_mcp' => 'Claude')

      put "#{path}/#{agent.id}/draft", params: { instructions: 'De uma pessoa' }, headers: admin.create_new_auth_token, as: :json
      expect(agent.reload).to have_attributes(draft_mcp_access: nil, draft_saved_by: admin)
    end
  end

  describe 'publishing' do
    it 'publishes the draft it read, with its name in the history, without turning the agent on' do
      agent.update!(enabled: false)
      revision = data(save(revision: read['revision'], instructions: 'Da IA'))['revision']

      payload = data(call_tool('publish_ai_agent_draft', agent_id: agent.id, revision: revision))

      expect(payload).to include('has_draft' => false, 'on' => false)
      expect(agent.reload).to have_attributes(instructions: 'Da IA', draft: nil, draft_mcp_access: nil, enabled: false)
      versions = data(call_tool('list_ai_agent_versions', agent_id: agent.id))['versions']
      expect(versions.first).to include('saved_by' => 'Claude (external AI)', 'current' => true)
      number = versions.first['number']
      expect(data(call_tool('get_ai_agent_version', agent_id: agent.id, number: number)).dig('config', 'instructions')).to eq('Da IA')
      expect(refusal(call_tool('publish_ai_agent_draft', agent_id: agent.id, revision: payload['revision']))).to include('no draft')
    end

    it 'leaves a draft older than what is published for a person' do
      save(revision: read['revision'], instructions: 'Da IA')
      agent.reload.update!(handoff_message: 'Outra')
      Crm::AiAgents::Versions.new(agent, user: access.created_by).record('published')
      expect(read['draft_outdated']).to be(true)

      text = refusal(call_tool('publish_ai_agent_draft', agent_id: agent.id, revision: read['revision']))

      expect(text).to include('An administrator has to compare')
      expect(agent.reload.handoff_message).to eq('Outra')
    end
  end

  describe 'inboxes' do
    def set_limit(**arguments)
      call_tool('set_inbox_ai_reply_limit', inbox_id: inbox.id, **arguments)
    end

    it 'changes how many answers a conversation gets in an inbox, with the name of the access in the trail' do
      expect(data(set_limit(reply_limit: 8, previous_reply_limit: 20))).to eq('inbox_id' => inbox.id, 'inbox_name' => 'WhatsApp Loja',
                                                                              'ai_reply_limit' => 8)

      expect(inbox.reload.ai_reply_limit).to eq(8)
      expect(data(call_tool('list_options'))['inboxes'].first).to include('ai_reply_limit' => 8)
      expect(Audited::Audit.where(action: 'mcp_call').last.audited_changes).to eq(
        'access_name' => 'Claude', 'tool' => 'set_inbox_ai_reply_limit', 'ok' => true, 'inbox_id' => inbox.id,
        'inbox_name' => 'WhatsApp Loja', 'reply_limit' => [20, 8]
      )
      expect(Audited::Audit.where(auditable: inbox, action: 'update')).to be_empty
    end

    it 'refuses a limit somebody changed after the read, out of range, or of another account' do
      inbox.update!(ai_reply_limit: 30)
      other = create(:inbox, account: foreign.account)

      expect(refusal(set_limit(reply_limit: 8, previous_reply_limit: 20))).to include('is 30 now, not 20')
      expect(refusal(set_limit(reply_limit: 201, previous_reply_limit: 30))).to eq(I18n.t('crm_ai_agents.errors.reply_limit_invalid', locale: :en))
      expect(refusal(call_tool('set_inbox_ai_reply_limit', inbox_id: other.id, reply_limit: 8, previous_reply_limit: 20)))
        .to include('not found in this account')
      expect([inbox.reload.ai_reply_limit, other.reload.ai_reply_limit]).to eq([30, 20])
      expect(Audited::Audit.where(action: 'mcp_call').order(:id).map { |audit| audit.audited_changes.values_at('ok', 'inbox_id') })
        .to eq([[false, inbox.id], [false, inbox.id], [false, nil]])
    end

    it 'never links an agent to an inbox' do
      arguments = { inbox_id: inbox.id, reply_limit: 8, previous_reply_limit: 20, add_agent_ids: [agent.id] }

      expect(refusal(call_tool('set_inbox_ai_reply_limit', arguments))).to include('Unknown argument: add_agent_ids.')
      expect(agent.inboxes).to eq([])
    end
  end

  describe 'testing' do
    let(:client) { instance_double(Crm::Ai::Client) }
    let(:usage) { create(:crm_ai_usage, account: account, feature: 'test', input_tokens: 10, output_tokens: 5, cost_cents: 0.2) }
    let(:question) { [{ role: 'user', content: 'Qual o horário?' }] }

    before do
      allow(Crm::Ai::Client).to receive(:new).and_return(client)
      allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: 'Das 9h às 18h.', tool_calls: [], usage: usage))
    end

    it 'asks the draft for an answer and sends nothing' do
      save(revision: read['revision'], instructions: 'Instruções do rascunho')

      payload = nil
      expect { payload = data(call_tool('test_ai_agent_draft', agent_id: agent.id, messages: question)) }
        .not_to(change { [Message.count, Conversation.count, CrmOutboundMessage.count] })

      expect(payload).to include('reply' => 'Das 9h às 18h.', 'tested' => 'draft', 'input_tokens' => 10)
      expect(client).to have_received(:chat).with(hash_including(system: include('Instruções do rascunho')))
      expect(Audited::Audit.where(action: 'mcp_call').last.audited_changes.to_json).not_to include('horário')
    end

    it 'stops at the tests of an hour and refuses a conversation it cannot test' do
      stub_const('Mcp::AiAgents::AgentTools::TESTS_PER_HOUR', 1)
      invalid = call_tool('test_ai_agent_draft', agent_id: agent.id, messages: [{ role: 'assistant', content: 'Oi' }])
      expect(refusal(invalid)).to include('last message must be from the customer')
      expect(refusal(call_tool('test_ai_agent_draft', agent_id: agent.id, messages: [{ role: 'system', content: 'x' }]))).to include('role')

      data(call_tool('test_ai_agent_draft', agent_id: agent.id, messages: question))
      expect(refusal(call_tool('test_ai_agent_draft', agent_id: agent.id, messages: question))).to include('1 times an hour')
      expect(client).to have_received(:chat).once
    end
  end

  describe 'runs' do
    let(:contact) { create(:contact, account: account, name: 'Maria Cliente', email: 'maria@example.com') }
    let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact) }

    def create_run(**attributes)
      CrmAiRun.create!(account: account, conversation: conversation, crm_ai_agent: agent, kind: 'message', source_id: 1,
                       finished_at: Time.current, **attributes)
    end

    it 'shows what happened without the customer' do
      create(:message, account: account, inbox: inbox, conversation: conversation, content: 'Meu CPF é 123', message_type: :incoming)
      steps = [{ type: 'action', agent: 'Luna', action: 'move_card', status: 'done' }, { type: 'handoff', agent: 'Luna', reason: 'customer_asked' }]
      run = create_run(outcome: 'handoff', cost_cents: 1.5, input_tokens: 9, steps: steps)
      create_run(outcome: 'replied')

      listed = data(call_tool('list_ai_runs', agent_id: agent.id))['runs']
      expect(listed.size).to eq(2)
      expect(listed.last).to include('id' => run.id, 'outcome' => 'handoff', 'reason' => 'customer_asked', 'cost_cents' => 1.5,
                                     'tools_used' => %w[move_card handoff], 'inbox_name' => 'WhatsApp Loja')
      payload = data(call_tool('get_ai_run', run_id: run.id))
      expect(payload['steps'].size).to eq(2)
      expect(payload.to_json).not_to include('Maria', 'CPF', conversation.contact_inbox.source_id)
      expect(payload.keys).not_to include('conversation_id', 'contact_id')
    end

    it 'filters the failures, pages and keeps to the account' do
      stub_const('Mcp::AiAgents::RunTools::PER_PAGE', 1)
      failed = create_run(outcome: 'not_sent', problem: 'provider_error')
      create_run(outcome: 'replied')
      other = create(:conversation)
      foreign_run = CrmAiRun.create!(account: other.account, conversation: other, kind: 'message', source_id: 1, outcome: 'replied')

      expect(data(call_tool('list_ai_runs', failures_only: true))).to include('runs' => [include('id' => failed.id)], 'next_page' => nil)
      expect(data(call_tool('list_ai_runs'))['next_page']).to eq(2)
      expect(data(call_tool('list_ai_runs', page: 2))).to include('runs' => [include('id' => failed.id)], 'next_page' => nil)
      expect(refusal(call_tool('get_ai_run', run_id: foreign_run.id))).to include('not found')
    end
  end

  describe 'articles' do
    def article(id)
      data(call_tool('get_knowledge_article', article_id: id))
    end

    it 'creates the article turned off, out of what the agents read' do
      payload = data(call_tool('create_knowledge_article', title: 'Trocas', content: 'Até 30 dias.'))

      item = CrmKnowledgeItem.find(payload['id'])
      expect(item).to have_attributes(account_id: account.id, active: false, source: 'mcp', mcp_access: access, created_by: nil)
      expect(CrmKnowledgeItem.active.where(account: account)).to be_empty

      changed = data(call_tool('update_knowledge_article', article_id: item.id, revision: payload['revision'], content: 'Até 7 dias.'))
      expect(changed).to include('id' => item.id, 'content' => 'Até 7 dias.', 'on' => false)
    end

    it 'turns a change of an article into a new version, that takes its place when a person turns it on' do
      item = create(:crm_knowledge_item, account: account, title: 'Entrega', content: 'Em 5 dias.')

      payload = data(call_tool('update_knowledge_article', article_id: item.id, revision: article(item.id)['revision'], content: 'Em 3 dias.'))

      expect(payload).to include('title' => 'Entrega', 'content' => 'Em 3 dias.', 'on' => false, 'replaces_article_id' => item.id)
      expect(item.reload).to have_attributes(content: 'Em 5 dias.', active: true)
      again = call_tool('update_knowledge_article', article_id: item.id, revision: article(item.id)['revision'], content: 'Em 2 dias.')
      expect(refusal(again)).to include("Article #{payload['id']} is already a new version")

      path = "/api/v1/accounts/#{account.id}/crm/knowledge_items"
      get path, headers: access.created_by.create_new_auth_token
      shown = response.parsed_body['payload'].find { |row| row['id'] == payload['id'] }
      expect(shown).to include('mcp_access_name' => 'Claude', 'replaces_title' => 'Entrega')
      patch "#{path}/#{payload['id']}", params: { active: true, revision: shown['revision'] },
                                        headers: access.created_by.create_new_auth_token, as: :json
      expect(response).to have_http_status(:success)
      expect(CrmKnowledgeItem.active.where(account: account).pluck(:content)).to eq(['Em 3 dias.'])
    end

    it 'keeps the agent of an article that only one agent reads' do
      item = create(:crm_knowledge_item, account: account, crm_ai_agent: agent)
      expect(article(item.id)).to include('only_read_by_agent_id' => agent.id)

      payload = data(call_tool('update_knowledge_article', article_id: item.id, revision: article(item.id)['revision'], content: 'Novo'))

      expect(payload).to include('only_read_by_agent_id' => agent.id, 'replaces_article_id' => item.id)
      expect(CrmKnowledgeItem.find(payload['id']).crm_ai_agent).to eq(agent)
    end

    it 'puts the new version in the place of the old one for the agents that chose it' do
      item = create(:crm_knowledge_item, account: account)
      other = create(:crm_knowledge_item, account: account)
      agent.update!(knowledge_scope: 'selected', knowledge_item_ids: [item.id])
      whole = create(:crm_ai_agent, account: account)
      drafting = create(:crm_ai_agent, account: account)
      Crm::AiAgents::Versions.new(drafting, user: access.created_by)
                             .save_draft!('knowledge_scope' => 'selected', 'knowledge_item_ids' => [item.id, other.id])

      payload = data(call_tool('update_knowledge_article', article_id: item.id, revision: article(item.id)['revision'], content: 'Novo'))
      expect(agent.reload.knowledge_item_ids).to eq([item.id])
      CrmKnowledgeItem.find(payload['id']).update!(active: true)

      expect(agent.reload.knowledge_item_ids).to eq([payload['id']])
      expect(CrmKnowledgeItem.active.readable_by(agent).pluck(:content)).to eq(['Novo'])
      expect(drafting.reload.draft['knowledge_item_ids']).to eq([other.id, payload['id']])
      expect(whole.reload).to have_attributes(knowledge_item_ids: [], draft: nil)
    end

    it 'records the change in the history of the agents, and a draft that was up to date stays up to date' do
      item = create(:crm_knowledge_item, account: account)
      agent.update!(knowledge_scope: 'selected', knowledge_item_ids: [item.id])
      Crm::AiAgents::Versions.new(agent, user: access.created_by).change!('edited') { nil }
      save(revision: read['revision'], instructions: 'Rascunho da IA')
      payload = data(call_tool('update_knowledge_article', article_id: item.id, revision: article(item.id)['revision'], content: 'Novo'))

      Current.user = access.created_by
      CrmKnowledgeItem.find(payload['id']).update!(active: true)
      Current.reset

      versions = data(call_tool('list_ai_agent_versions', agent_id: agent.id))['versions']
      expect(versions.first).to include('source' => 'article_replaced', 'saved_by' => access.created_by.name, 'current' => true,
                                        'changed_fields' => ['knowledge_item_ids'])
      expect(read).to include('draft_outdated' => false, 'draft_changes' => ['instructions'], 'published_knowledge_off' => [])
    end

    it 'says which chosen articles are off, for example after going back to a version from before the new one' do
      item = create(:crm_knowledge_item, account: account, title: 'Entrega')
      agent.update!(knowledge_scope: 'selected', knowledge_item_ids: [item.id])
      Crm::AiAgents::Versions.new(agent, user: access.created_by).change!('edited') { nil }
      payload = data(call_tool('update_knowledge_article', article_id: item.id, revision: article(item.id)['revision'], content: 'Novo'))
      CrmKnowledgeItem.find(payload['id']).update!(active: true)

      Crm::AiAgents::Versions.new(agent.reload, user: access.created_by).restore!(agent.versions.find_by!(number: 1))

      expect(agent.reload.knowledge_item_ids).to eq([item.id])
      expect(read['published_knowledge_off']).to eq([{ 'kind' => 'article', 'id' => item.id, 'name' => 'Entrega' }])
    end

    it 'lists the files without their text, and only the ones of the account' do
      file = create(:crm_knowledge_file, account: account, name: 'precos.txt', text: 'Camiseta custa 50 reais')
      create(:crm_knowledge_file)

      response = call_tool('list_knowledge_files')

      expect(data(response)['files']).to match([include('id' => file.id, 'name' => 'precos.txt', 'on' => true, 'ready' => true)])
      expect(data(response).to_json).not_to include('Camiseta')
    end

    it 'refuses an old read, and does not edit what a person touched' do
      payload = data(call_tool('create_knowledge_article', title: 'Trocas', content: 'Até 30 dias.'))
      item = CrmKnowledgeItem.find(payload['id'])
      item.update!(content: 'Revisto por uma pessoa', updated_by: access.created_by)

      stale = call_tool('update_knowledge_article', article_id: item.id, revision: payload['revision'], content: 'x')
      expect(refusal(stale)).to include('changed after you read it')

      data(call_tool('update_knowledge_article', article_id: item.id, revision: article(item.id)['revision'], content: 'Outra vez'))
      expect(item.reload.content).to eq('Revisto por uma pessoa')
    end

    it 'stops when too many wait for a person' do
      stub_const('Mcp::AiAgents::ArticleTools::MAX_WAITING', 1)
      data(call_tool('create_knowledge_article', title: 'Um', content: 'x'))

      expect(refusal(call_tool('create_knowledge_article', title: 'Dois', content: 'x'))).to include('already 1 articles')
      expect(data(call_tool('list_knowledge_articles', status: 'off'))['articles'].size).to eq(1)
      expect(data(call_tool('list_knowledge_articles', status: 'on'))['articles']).to eq([])
    end
  end
end
