require 'rails_helper'

RSpec.describe Crm::AiAgents::Responder do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:human) { create(:user, account: account, role: :agent) }
  let(:team) { create(:team, account: account) }
  let!(:agent) do
    create(:crm_ai_agent, account: account, name: 'Luna').tap do |item|
      item.crm_ai_agent_inboxes.create!(inbox: inbox)
    end
  end
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:client) { instance_double(Crm::Ai::Client) }
  let(:bot) { agent.agent_bot }

  before do
    create(:inbox_member, inbox: inbox, user: human)
    allow(Crm::Ai::Client).to receive(:new).and_return(client)
  end

  def customer_says(text)
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming,
                     sender: conversation.contact, content: text)
  end

  def success(content, tool_calls: [])
    Crm::Ai::Result.success(content: content, tool_calls: tool_calls, usage: nil)
  end

  # Runs the responder and the Crm::Outbound deliveries it queued.
  def respond(message)
    perform_enqueued_jobs(only: Crm::OutboundDeliveryJob) { described_class.new(message).perform }
  end

  def ai_rows
    CrmOutboundMessage.where(conversation: conversation, source_type: 'ai_agent')
  end

  def bot_replies
    conversation.messages.outgoing.where(private: false, sender: bot)
  end

  it 'answers the last customer message once, as the agent bot, with history and knowledge' do
    create(:crm_knowledge_item, account: account, title: 'Horário', content: 'Abrimos das 9h às 18h.')
    customer_says('Olá')
    message = customer_says('Que horas vocês abrem?')
    allow(client).to receive(:chat).and_return(success('Abrimos às 9h.'))

    respond(message)
    respond(message)

    expect(bot_replies.pluck(:content)).to eq(['Abrimos às 9h.'])
    expect(ai_rows.pluck(:status, :source_id, :sender_id)).to eq([['sent', message.id, bot.id]])
    expect(client).to have_received(:chat).once.with(
      hash_including(messages: [{ role: 'user', content: 'Olá' }, { role: 'user', content: 'Que horas vocês abrem?' }],
                     system: a_string_including('Seja cordial.', 'Abrimos das 9h às 18h.'),
                     tools: [Crm::AiAgents::HandoffTool])
    )
    expect(Crm::Ai::Client).to have_received(:new).with(account: account, feature: 'agent', source: agent, conversation: conversation,
                                                        agent: agent)
    expect(conversation.reload).to be_pending
    expect(conversation.messages.where(sender: bot).last.send(:human_response?)).to be(false)
  end

  it 'does not answer, or spend with, who is in the blacklist', :aggregate_failures do
    message = customer_says('Olá')
    ContactBlacklist.add!(conversation.contact)

    respond(message)

    expect(bot_replies).to be_empty
    expect(Crm::Ai::Client).not_to have_received(:new)
  end

  it 'does not answer, or spend with, a contact with the AI blocked', :aggregate_failures do
    message = customer_says('Olá')
    CrmContactAiBlock.block!(conversation.contact)

    respond(message)

    expect(bot_replies).to be_empty
    expect(Crm::Ai::Client).not_to have_received(:new)
    expect(CrmAiHandoff.exists?(conversation_id: conversation.id)).to be(false)
  end

  it 'drops the answer written while the AI was blocked for the contact', :aggregate_failures do
    message = customer_says('Olá')
    allow(client).to receive(:chat) do
      CrmContactAiBlock.block!(conversation.contact)
      success('Oi!')
    end

    respond(message)

    expect(bot_replies).to be_empty
    expect(CrmAiRun.last).to have_attributes(outcome: 'not_used')
    expect(CrmAiHandoff.exists?(conversation_id: conversation.id)).to be(false)
  end

  it 'adds the account knowledge base and the contact notes to the prompt' do
    create(:crm_knowledge_item, account: account, title: 'Frete', content: 'Frete grátis acima de R$ 200.')
    create(:crm_contact_memory, account: account, contact: conversation.contact, content: 'Cliente VIP.')
    message = customer_says('Quanto é o frete?')
    allow(client).to receive(:chat).and_return(success('É grátis acima de R$ 200.'))

    respond(message)

    expect(client).to have_received(:chat).with(
      hash_including(system: a_string_including("### Frete\nFrete grátis acima de R$ 200.", '- Cliente VIP.'))
    )
  end

  it 'knows the other conversation open at the same time, both ways, and records it', :aggregate_failures do
    contact = create(:contact, account: account, phone_number: '+5511988887777')
    messages = ['Quero trocar o tênis', 'Vocês trocam tênis?'].map do |text|
      channel = create(:channel_whatsapp, account: account, sync_templates: false, validate_provider_config: false)
      agent.crm_ai_agent_inboxes.create!(inbox: channel.inbox)
      chat = create(:conversation, account: account, inbox: channel.inbox, contact: contact, status: :pending)
      create(:message, account: account, inbox: channel.inbox, conversation: chat, message_type: :incoming, sender: contact, content: text)
    end
    prompts = []
    allow(client).to receive(:chat) do |args|
      prompts << args[:system]
      success('Trocamos sim.')
    end

    messages.each { |message| described_class.new(message).perform }

    expect(prompts.size).to eq(2)
    expect(prompts.first).to include('open now, answered by the AI', 'Customer: Vocês trocam tênis?')
    expect(prompts.last).to include('open now, answered by the AI', 'Customer: Quero trocar o tênis')
    expect(CrmAiRun.all.map { |run| run.steps.first['conversations'] }).to eq([1, 1])
  end

  it 'knows the company memory with any choice of the base, also after passing the conversation' do
    create(:crm_company_memory, account: account, content: 'Rua das Flores, 10.')
    finance = create(:crm_ai_agent, account: account, name: 'Financeiro', knowledge_scope: 'selected',
                                    knowledge_item_ids: [create(:crm_knowledge_item, account: account).id])
    agent.update!(role: 'triage')
    agent.routes.create!(target_agent: finance)
    call = { id: 'c1', name: 'transfer_to_agent', arguments: { 'agent_id' => finance.id, 'summary' => 'Endereço' } }
    prompts = []
    allow(client).to receive(:chat) do |args|
      prompts << args[:system]
      prompts.one? ? success('', tool_calls: [call]) : success('Rua das Flores, 10.')
    end

    respond(customer_says('Onde fica a loja?'))

    expect(prompts.size).to eq(2)
    expect(prompts).to all(include('- Rua das Flores, 10.').and(include('come only from the instructions, the company memory')))
  end

  it 'reads only what each agent may read, also after passing the conversation' do
    shipping = create(:crm_knowledge_item, account: account, title: 'Frete', content: 'Frete grátis.')
    billing = create(:crm_knowledge_file, account: account, name: 'boletos.txt', text: 'Boleto vence em 3 dias.')
    finance = create(:crm_ai_agent, account: account, name: 'Financeiro', knowledge_scope: 'selected', knowledge_file_ids: [billing.id])
    agent.update!(role: 'triage', knowledge_scope: 'selected', knowledge_item_ids: [shipping.id])
    agent.routes.create!(target_agent: finance)
    call = { id: 'c1', name: 'transfer_to_agent', arguments: { 'agent_id' => finance.id, 'summary' => 'Boleto' } }
    prompts = []
    allow(client).to receive(:chat) do |args|
      prompts << args[:system]
      prompts.one? ? success('', tool_calls: [call]) : success('Vence em 3 dias.')
    end

    respond(customer_says('Frete e boleto?'))

    expect(prompts.first).to include('Frete grátis.')
    expect(prompts.first).not_to include('Boleto vence')
    expect(prompts.second).to include('Boleto vence')
    expect(prompts.second).not_to include('Frete grátis.')
  end

  it 'says it will confirm, naming nobody, and passes to the team when the answer is not in the base and there are no cases' do
    agent.update!(handoff_message: 'Vou conectá-lo com um de nossos atendentes.')
    message = customer_says('Vocês consertam relógio?')
    call = { id: 'c1', name: 'handoff', arguments: { 'reason' => 'no_information', 'summary' => 'Quer conserto',
                                                     'question' => 'Vocês consertam relógio?' } }
    allow(client).to receive(:chat).and_return(success('Acho que sim!', tool_calls: [call]))
    account.update!(locale: 'pt_BR')

    respond(message)

    expect(client).to have_received(:chat).with(hash_including(system: a_string_including('do not answer it', 'reason no_information')))
    expect(bot_replies.pluck(:content)).to eq(['Vou confirmar essa informação e já te retorno.'])
    expect(CrmAiHandoff.last).to have_attributes(reason: 'requested_by_ai', summary: 'Quer conserto',
                                                 pending_question: 'Vocês consertam relógio?')
  end

  it 'only answers the newest customer message (debounce)' do
    first = customer_says('Oi')
    customer_says('Tudo bem?')
    allow(client).to receive(:chat)

    respond(first)

    expect(client).not_to have_received(:chat)
  end

  it 'stays quiet when a human is assigned, the agent is off or the inbox has no agent' do
    message = customer_says('Oi')
    allow(client).to receive(:chat)

    conversation.update!(assignee: human)
    respond(message)
    conversation.update!(assignee: nil)
    agent.update!(enabled: false)
    respond(message)
    agent.update!(enabled: true)
    agent.crm_ai_agent_inboxes.destroy_all
    respond(message)

    expect(client).not_to have_received(:chat)
  end

  it 'hands off through the tool: team, agent, open status, note, customer message and AI paused' do
    create(:team_member, team: team, user: human)
    agent.update!(handoff_team_id: team.id, handoff_assignee_id: human.id, handoff_message: 'Vou chamar uma pessoa.')
    message = customer_says('Quero falar com um humano')
    call = { id: 'c1', name: 'handoff', arguments: { 'reason' => 'customer_asked', 'summary' => 'Cliente quer atendente' } }
    allow(client).to receive(:chat).and_return(success('Transferindo.', tool_calls: [call]))

    respond(message)

    handoff = CrmAiHandoff.find_by!(conversation: conversation)
    expect(handoff).to have_attributes(reason: 'customer_asked', status: 'open', summary: 'Cliente quer atendente', crm_ai_agent: agent)
    expect(conversation.reload).to have_attributes(status: 'open', team_id: team.id, assignee_id: human.id)
    expect(bot_replies.pluck(:content)).to eq(['Vou chamar uma pessoa.'])
    note = conversation.messages.where(private: true, sender: bot).last
    expect(note.content).to include('Luna', 'Cliente quer atendente')

    respond(customer_says('Alô?'))
    expect(client).to have_received(:chat).once
  end

  describe 'with a tool of another system' do
    include_context 'with CRM AI account key encryption'

    let(:tool) { create(:crm_ai_tool, account: account, name: 'Consultar pedido') }
    let(:run) { CrmAiRun.where(conversation: conversation).last }

    before do
      allow(Resolv).to receive(:getaddresses).and_call_original
      allow(Resolv).to receive(:getaddresses).with('api.example.com').and_return(['93.184.216.34'])
      agent.update!(tool_choices: [{ tool_id: tool.id, mode: 'read' }])
      account.update!(locale: 'pt_BR')
    end

    # RubyLLM runs the tools inside the provider call: here the fake client does it.
    def model_calls_tool(answer)
      allow(client).to receive(:chat) do |args|
        args[:tools].find { |item| item.respond_to?(:record) }.execute(order_id: 'A1')
        success(answer)
      end
    end

    it 'answers with what the tool returned and leaves only its status in the run' do
      stub_request(:get, 'https://api.example.com/orders/A1').to_return(status: 200, body: '{"status":"enviado"}',
                                                                        headers: { 'Content-Type' => 'application/json' })
      model_calls_tool('Seu pedido foi enviado.')

      respond(customer_says('Cadê meu pedido A1?'))

      expect(client).to have_received(:chat).with(hash_including(system: a_string_including('Tools of other systems'),
                                                                 tools: [Crm::AiAgents::HandoffTool, an_instance_of(Crm::AiTools::HttpTool)]))
      expect(bot_replies.pluck(:content)).to eq(['Seu pedido foi enviado.'])
      expect(run.steps.find { |step| step['type'] == 'tool' }).to include('agent' => 'Luna', 'tool' => 'Consultar pedido', 'mode' => 'read',
                                                                          'status' => 'ok', 'http_status' => 200)
      expect(run.steps.to_json).not_to include('enviado', 'A1', 'token-ficticio')
    end

    it 'never sends what the model invented when the tool fails: a person takes over' do
      stub_request(:get, 'https://api.example.com/orders/A1').to_return(status: 503)
      model_calls_tool('Seu pedido chega amanhã!')

      respond(customer_says('Cadê meu pedido A1?'))

      expect(bot_replies.pluck(:content)).to eq([I18n.t('crm_ai_agents.handoff.tool_failed', locale: :pt_BR)])
      handoff = CrmAiHandoff.find_by!(conversation: conversation)
      expect(handoff).to have_attributes(reason: 'tool_failed', status: 'open')
      expect(handoff.summary).to include('Consultar pedido')
      expect(run.steps.pluck('type')).to include('tool')
      expect(run.steps.find { |step| step['type'] == 'tool' }).to include('status' => 'server_error', 'http_status' => 503)
      expect(conversation.reload).to be_open
    end
  end

  describe 'when the key of its provider is removed' do
    include_context 'with CRM AI account key encryption'

    it 'stops answering with AI and hands the conversation to a person, without trying another provider' do
      create(:crm_ai_setting, :active, :with_api_key, account: account)
      create(:crm_ai_provider_key, account: account, provider: 'anthropic')
      agent.update!(provider: 'openai', model: 'gpt-6-luna')
      CrmAiProviderKey.for(account, 'openai').destroy!
      allow(Crm::Ai::Client).to receive(:new).and_call_original

      respond(customer_says('Oi'))

      expect(bot_replies).to be_empty
      expect(CrmAiHandoff.where(conversation: conversation).pluck(:reason, :summary)).to eq([%w[ai_unavailable provider_missing]])
      expect(CrmAiUsage.sole).to have_attributes(status: 'blocked_provider', provider: nil)
      expect(a_request(:any, /openai|anthropic/)).not_to have_been_made
    end
  end

  it 'records one ai_unavailable handoff and says nothing to the customer when the AI is blocked' do
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.blocked(:provider_missing, usage: nil))

    respond(customer_says('Oi'))
    respond(customer_says('Oi de novo'))

    expect(CrmAiHandoff.where(conversation: conversation).pluck(:reason, :summary)).to eq([%w[ai_unavailable provider_missing]])
    expect(bot_replies).to be_empty
    expect(client).to have_received(:chat).once
  end

  it 'treats provider errors and empty replies as unavailable' do
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.failure('timeout', usage: nil))
    respond(customer_says('Oi'))
    expect(CrmAiHandoff.last).to have_attributes(reason: 'ai_unavailable', summary: 'timeout')

    CrmAiHandoff.last.release!
    allow(client).to receive(:chat).and_return(success(' '))
    respond(customer_says('Oi?'))
    expect(CrmAiHandoff.where(reason: 'ai_unavailable').count).to eq(2)
    expect(bot_replies).to be_empty
  end

  it 'sends the reply through Crm::Outbound, so a closed sending window holds it' do
    travel_to(Time.utc(2026, 12, 16, 12, 0, 0)) do
      create(:crm_send_guard, inbox: inbox, window_start: '20:00', window_end: '21:00')
      message = customer_says('Oi')
      allow(client).to receive(:chat).and_return(success('Olá!'))

      respond(message)
      respond(message)

      expect(bot_replies).to be_empty
      expect(ai_rows.pluck(:status, :content, :source_id)).to eq([['queued', 'Olá!', message.id]])
      expect(ai_rows.first.scheduled_at).to eq(Time.utc(2026, 12, 16, 20, 0, 0))
      expect(client).to have_received(:chat).once
    end
  end

  it 'drops a queued AI answer when a person takes the conversation before it goes out' do
    travel_to(Time.utc(2026, 12, 16, 12, 0, 0)) do
      create(:crm_send_guard, inbox: inbox, window_start: '20:00', window_end: '21:00')
      allow(client).to receive(:chat).and_return(success('Olá!'))
      respond(customer_says('Oi'))
      expect(ai_rows.pluck(:status)).to eq(['queued'])

      # Assigned from the conversation screen: no public reply, so nothing cancels the row before delivery.
      conversation.update!(assignee: human)
      travel_to(Time.utc(2026, 12, 16, 20, 0, 0))
      Crm::OutboundDeliveryJob.perform_now(ai_rows.first.id)

      expect(ai_rows.pluck(:status, :error_code)).to eq([%w[skipped human_took_over]])
      expect(bot_replies).to be_empty
    end
  end

  it 'drops a queued AI answer when the AI was paused or the conversation closed' do
    travel_to(Time.utc(2026, 12, 16, 12, 0, 0)) do
      create(:crm_send_guard, inbox: inbox, window_start: '20:00', window_end: '21:00')
      allow(client).to receive(:chat).and_return(success('Olá!'))
      respond(customer_says('Oi'))
      paused = ai_rows.last
      create(:crm_ai_handoff, account: account, conversation: conversation, crm_ai_agent: agent, reason: 'manual', status: 'acknowledged')

      other = create(:conversation, account: account, inbox: inbox)
      row = Crm::AiAgents.send_to_customer(agent: agent, conversation: other, content: 'Tchau', source_message_id: 1).first
      other.update!(status: :resolved)

      travel_to(Time.utc(2026, 12, 16, 20, 0, 0))
      Crm::OutboundDeliveryJob.perform_now(paused.id)
      Crm::OutboundDeliveryJob.perform_now(row.id)

      expect(paused.reload).to have_attributes(status: 'skipped', error_code: 'human_took_over')
      expect(row.reload).to have_attributes(status: 'skipped', error_code: 'conversation_closed')
    end
  end

  it 'drops a queued AI answer when the inbox has no AI agent any more' do
    travel_to(Time.utc(2026, 12, 16, 12, 0, 0)) do
      create(:crm_send_guard, inbox: inbox, window_start: '20:00', window_end: '21:00')
      allow(client).to receive(:chat).and_return(success('Olá!'))
      respond(customer_says('Oi'))
      CrmAiAgentInbox.where(inbox: inbox).destroy_all

      travel_to(Time.utc(2026, 12, 16, 20, 0, 0))
      Crm::OutboundDeliveryJob.perform_now(ai_rows.first.id)

      expect(ai_rows.pluck(:status, :error_code)).to eq([%w[skipped ai_turned_off]])
      expect(bot_replies).to be_empty
    end
  end

  it 'still sends the configured handoff message after the person is assigned' do
    travel_to(Time.utc(2026, 12, 16, 12, 0, 0)) do
      create(:crm_send_guard, inbox: inbox, window_start: '20:00', window_end: '21:00')
      agent.update!(handoff_assignee_id: human.id, handoff_message: 'Vou chamar uma pessoa.')
      call = { id: 'c1', name: 'handoff', arguments: { 'reason' => 'customer_asked' } }
      allow(client).to receive(:chat).and_return(success('', tool_calls: [call]))
      respond(customer_says('Quero um humano'))
      expect(conversation.reload.assignee_id).to eq(human.id)

      row = CrmOutboundMessage.find_by!(conversation: conversation, source_type: 'ai_handoff')
      travel_to(Time.utc(2026, 12, 16, 20, 0, 0))
      Crm::OutboundDeliveryJob.perform_now(row.id)

      expect(row.reload).to be_sent
      expect(bot_replies.pluck(:content)).to eq(['Vou chamar uma pessoa.'])
    end
  end

  it 'never sends the model text on a handoff without a handoff message and drops queued AI bubbles' do
    travel_to(Time.utc(2026, 12, 16, 12, 0, 0)) do
      create(:crm_send_guard, inbox: inbox, window_start: '20:00', window_end: '21:00')
      call = { id: 'c1', name: 'handoff', arguments: { 'reason' => 'customer_asked' } }
      allow(client).to receive(:chat).and_return(success('Olá!'), success('Texto interno do modelo.', tool_calls: [call]))

      respond(customer_says('Oi'))
      respond(customer_says('Quero um humano'))

      expect(agent.reload.handoff_message).to be_blank
      expect(ai_rows.pluck(:content, :status)).to eq([%w[Olá! cancelled]])
      expect(bot_replies).to be_empty
      expect(conversation.messages.where(private: true, sender: bot).count).to eq(1)
      expect(conversation.messages.pluck(:content)).not_to include('Texto interno do modelo.')
    end
  end

  describe 'asking a colleague' do
    let!(:finance) do
      create(:crm_ai_agent, account: account, name: 'Financeiro', instructions: 'Fale de boletos.')
    end

    before { agent.update!(consult_agent_ids: [finance.id]) }

    it 'lets the model ask while it answers, and this agent writes the only reply', :aggregate_failures do
      heard = nil
      allow(client).to receive(:chat) do |arguments|
        next success('Vence dia 10, segundo o financeiro.') if arguments[:prompt]

        heard = arguments[:tools].find { |tool| tool.is_a?(Crm::AiAgents::ConsultTool) }.execute(agent_id: finance.id, question: 'Vence quando?')
        success('Seu boleto vence dia 10.')
      end

      respond(customer_says('Quando vence meu boleto?'))

      expect(heard).to include(status: 'answered', answer: 'Vence dia 10, segundo o financeiro.')
      expect(bot_replies.pluck(:content)).to eq(['Seu boleto vence dia 10.'])
      expect(conversation.messages.where(private: true)).to be_empty
      expect(CrmAiConversationAgent.where(conversation: conversation)).to be_empty
      expect(CrmAiRun.sole.steps).to include(a_hash_including('type' => 'consult', 'to' => 'Financeiro'))
      expect(CrmAiRun.sole.steps.to_json).not_to include('Vence quando', 'segundo o financeiro')
    end
  end

  describe 'passing the conversation to another AI agent' do
    let!(:finance) do
      create(:crm_ai_agent, account: account, name: 'Financeiro', routing_description: 'Boletos e pagamentos',
                            instructions: 'Fale de boletos.')
    end

    def transfer_call(target_id)
      { id: 't1', name: 'transfer_to_agent', arguments: { 'agent_id' => target_id.to_s, 'summary' => 'Quer a 2a via do boleto' } }
    end

    before do
      agent.update!(role: 'triage')
      agent.routes.create!(target_agent: finance)
    end

    it 'lets the target answer the same message and never sends the router text' do
      allow(client).to receive(:chat).and_return(success('Texto do roteador.', tool_calls: [transfer_call(finance.id)]),
                                                 success('Seu boleto vence dia 10.'), success('Enviei por e-mail.'))

      message = customer_says('Preciso do boleto')
      respond(message)

      expect(client).to have_received(:chat).with(hash_including(system: a_string_including("id #{finance.id}", 'Boletos e pagamentos'),
                                                                 tools: [Crm::AiAgents::HandoffTool, Crm::AiAgents::TransferTool]))
      expect(client).to have_received(:chat).with(hash_including(system: a_string_including('Fale de boletos.'),
                                                                 tools: [Crm::AiAgents::HandoffTool]))
      expect(conversation.messages.outgoing.where(private: false).pluck(:content)).to eq(['Seu boleto vence dia 10.'])
      expect(conversation.messages.where(private: true, sender: bot).last.content).to include('Financeiro', 'Quer a 2a via do boleto')
      expect(ai_rows.pluck(:source_id, :sender_id)).to eq([[message.id, finance.agent_bot_id]])
      expect(CrmAiConversationAgent.find_by!(conversation: conversation)).to have_attributes(crm_ai_agent_id: finance.id,
                                                                                             routed_from_agent_id: agent.id)
      expect(conversation.messages.pluck(:content)).not_to include('Texto do roteador.')
    end

    it 'keeps the agent the conversation was passed to for the next customer message' do
      allow(client).to receive(:chat).and_return(success('Texto do roteador.', tool_calls: [transfer_call(finance.id)]),
                                                 success('Seu boleto vence dia 10.'), success('Enviei por e-mail.'))

      respond(customer_says('Preciso do boleto'))
      respond(customer_says('Pode mandar por e-mail?'))
      expect(client).to have_received(:chat).exactly(3).times
      expect(conversation.messages.outgoing.where(private: false, sender: finance.agent_bot).pluck(:content))
        .to eq(['Seu boleto vence dia 10.', 'Enviei por e-mail.'])
    end

    it 'hands off to people when the model names an agent it cannot pass to' do
      outsider = create(:crm_ai_agent, account: account)
      allow(client).to receive(:chat).and_return(success('Texto do roteador.', tool_calls: [transfer_call(outsider.id)]))

      respond(customer_says('Preciso do boleto'))

      expect(CrmAiHandoff.find_by!(conversation: conversation)).to have_attributes(reason: 'ai_unavailable', summary: 'invalid_transfer')
      expect(CrmAiConversationAgent.where(conversation: conversation)).to be_empty
      expect(conversation.messages.outgoing.where(private: false)).to be_empty
    end

    it 'never offers nor keeps an agent that is turned off' do
      target = agent.route_targets.first
      agent.route_targets.each { |item| item.update!(enabled: false) }
      CrmAiConversationAgent.assign!(conversation, target, from: agent)
      allow(client).to receive(:chat).and_return(success('Respondo eu.'))

      respond(customer_says('Oi'))

      expect(bot_replies.pluck(:content)).to eq(['Respondo eu.'])
      expect(client).to have_received(:chat).once.with(hash_including(tools: [Crm::AiAgents::HandoffTool]))
    end

    it 'lets another agent of the inbox answer when it is turned off during the AI call' do
      other = create(:crm_ai_agent, account: account, name: 'Nina')
      other.crm_ai_agent_inboxes.create!(inbox: inbox)
      allow(client).to receive(:chat) do
        agent.update!(enabled: false)
        success('Pronto.')
      end

      respond(customer_says('Oi'))

      expect(conversation.messages.outgoing.where(private: false).map(&:sender)).to eq([other.agent_bot])
    end

    it 'stops passing after the transfer limit and answers with the last agent' do
      finance.routes.create!(target_agent: agent)
      allow(client).to receive(:chat) do |**args|
        target = args[:system].include?('Fale de boletos.') ? agent : finance
        success('Posso ajudar?', tool_calls: [transfer_call(target.id)])
      end

      respond(customer_says('Oi'))

      expect(client).to have_received(:chat).exactly(described_class::MAX_TRANSFERS + 1).times
      expect(conversation.messages.outgoing.where(private: false).pluck(:content)).to eq(['Posso ajudar?'])
      expect(conversation.messages.where(private: true).count).to eq(described_class::MAX_TRANSFERS)
    end
  end

  context 'when the AI does not know the answer and has the case tool' do
    let(:benefits) { 'Quais são os benefícios da filiação?' }

    before do
      account.update!(locale: 'pt_BR')
      agent.update!(capabilities: %w[handoff open_case], handoff_message: 'Vou conectá-lo com um de nossos atendentes especialistas.')
    end

    def handoff_call(reason)
      { id: 'c1', name: 'handoff', arguments: { 'reason' => reason, 'summary' => 'Cliente quer saber os benefícios; não há na base.',
                                                'question' => benefits } }
    end

    it 'opens a case instead of a handoff, says it will confirm and keeps answering' do
      message = customer_says('Gostaria de informações sobre os benefícios da filiação')
      allow(client).to receive(:chat).and_return(success('Vou conectar você com um atendente.', tool_calls: [handoff_call('requested_by_ai')]))

      respond(message)

      expect(CrmAiHandoff.where(conversation: conversation)).to be_empty
      expect(SupportCase.find_by!(conversation: conversation)).to have_attributes(
        title: benefits, pending_question: benefits, details: 'Cliente quer saber os benefícios; não há na base.', crm_ai_agent: agent
      )
      expect(bot_replies.pluck(:content)).to eq(['Vou confirmar essa informação e já te retorno.'])
      expect(CrmAiRun.last.outcome).to eq('replied')

      respond(customer_says('Obrigado'))
      expect(client).to have_received(:chat).twice
    end

    it 'does the same for the reason no_information and writes in the case already open' do
      open_case = SupportCase.create!(conversation: conversation, crm_ai_agent: agent, title: 'Filiação', details: 'Benefícios')
      message = customer_says('E qual é o valor?')
      allow(client).to receive(:chat).and_return(success('Um momento.', tool_calls: [handoff_call('no_information')]))

      respond(message)

      expect(CrmAiHandoff.where(conversation: conversation)).to be_empty
      expect(open_case.events.where(kind: SupportCaseEvent::CUSTOMER_ADDED).pick(:content)).to include(benefits)
      expect(bot_replies.pluck(:content)).to eq(['Vou confirmar essa informação e já te retorno.'])
    end

    it 'keeps the handoff when the customer asked for a person or the matter needs one' do
      message = customer_says('Quero falar com um atendente, por favor')
      allow(client).to receive(:chat).and_return(success('', tool_calls: [handoff_call('requested_by_ai')]))
      respond(message)
      expect(CrmAiHandoff.find_by!(conversation: conversation).reason).to eq('requested_by_ai')
      expect(SupportCase.where(conversation: conversation)).to be_empty
      expect(bot_replies.pluck(:content)).to eq(['Vou conectá-lo com um de nossos atendentes especialistas.'])

      other = create(:conversation, account: account, inbox: inbox)
      complaint = create(:message, account: account, inbox: inbox, conversation: other, message_type: :incoming,
                                   sender: other.contact, content: 'Fui muito mal tratado na loja')
      allow(client).to receive(:chat).and_return(success('', tool_calls: [handoff_call('needs_person')]))
      respond(complaint)
      expect(CrmAiHandoff.find_by!(conversation: other).reason).to eq('requested_by_ai')
      expect(SupportCase.where(conversation: other)).to be_empty
    end

    it 'tells the model to open a case and to name nobody when it does not know' do
      message = customer_says('Oi')
      allow(client).to receive(:chat).and_return(success('Olá!'))

      respond(message)

      expect(client).to have_received(:chat).with(hash_including(
                                                    system: a_string_including('you will confirm this information and get back soon',
                                                                               'Do not mention a person, an attendant, the team',
                                                                               'Call the handoff tool only when the customer asks for a person')
                                                  ))
    end
  end

  context 'with action capabilities' do
    let(:funnel) { create(:crm_funnel, :with_stages, account: account, name: 'Vendas') }
    let(:stage) { funnel.stages.find_by!(name: 'Em andamento') }

    before do
      funnel.funnel_inboxes.create!(inbox: inbox)
      agent.update!(capabilities: %w[handoff move_card])
    end

    it 'offers the action tools with their choices, answers and then moves the card' do
      message = customer_says('Quero fechar o plano anual')
      call = { id: 'c1', name: 'move_card', arguments: { 'stage_id' => stage.id.to_s } }
      allow(client).to receive(:chat).and_return(success('Ótimo, vou preparar.', tool_calls: [call]))

      respond(message)

      expect(client).to have_received(:chat).with(
        hash_including(tools: [Crm::AiAgents::HandoffTool, Crm::AiAgents::MoveCardTool],
                       system: a_string_including('## Actions you can take', "stage id #{stage.id}: Vendas > Em andamento"))
      )
      expect(bot_replies.pluck(:content)).to eq(['Ótimo, vou preparar.'])
      expect(funnel.tasks.find_by!(conversation: conversation).stage_id).to eq(stage.id)
      expect(conversation.messages.where(private: true, sender: bot).last.content).to include('Vendas > Em andamento')
    end

    it 'also applies the actions of an answer that hands off' do
      message = customer_says('Quero falar com alguém sobre o contrato')
      calls = [{ id: 'c1', name: 'move_card', arguments: { 'stage_id' => stage.id } },
               { id: 'c2', name: 'handoff', arguments: { 'reason' => 'customer_asked', 'summary' => 'Contrato' } }]
      allow(client).to receive(:chat).and_return(success('Chamando.', tool_calls: calls))

      respond(message)

      expect(CrmAiHandoff.where(conversation: conversation).count).to eq(1)
      expect(funnel.tasks.find_by!(conversation: conversation).stage_id).to eq(stage.id)
    end

    it 'does nothing when a person took the conversation during the AI call' do
      message = customer_says('Quero fechar')
      call = { id: 'c1', name: 'move_card', arguments: { 'stage_id' => stage.id } }
      allow(client).to receive(:chat) do
        conversation.update!(assignee: human)
        success('Ok', tool_calls: [call])
      end

      respond(message)

      expect(CrmTask.where(conversation: conversation)).to be_empty
      expect(bot_replies).to be_empty
    end

    context 'when the funnel resolves the conversation of won or lost cards' do
      let(:won) { funnel.won_stage }

      before { funnel.update!(resolve_conversation_on_task_done: true) }

      # Funnel events first, deliveries after: the order that hurts in production.
      def respond_with_funnel_events(message)
        perform_enqueued_jobs(only: EventDispatcherJob) { described_class.new(message).perform }
        perform_enqueued_jobs(only: Crm::OutboundDeliveryJob)
      end

      def win_call
        { id: 'w1', name: 'move_card', arguments: { 'stage_id' => won.id } }
      end

      it 'keeps the conversation open and still delivers the reply' do
        allow(client).to receive(:chat).and_return(success('Fechado, obrigado!', tool_calls: [win_call]))

        respond_with_funnel_events(customer_says('Pode fechar o anual'))

        expect(funnel.tasks.find_by!(conversation: conversation).stage_id).to eq(won.id)
        expect(conversation.reload).not_to be_resolved
        expect(bot_replies.pluck(:content)).to eq(['Fechado, obrigado!'])
      end

      it 'keeps the handoff the agent just made' do
        calls = [win_call, { id: 'h1', name: 'handoff', arguments: { 'reason' => 'customer_asked', 'summary' => 'Contrato' } }]
        allow(client).to receive(:chat).and_return(success('Chamando.', tool_calls: calls))

        respond_with_funnel_events(customer_says('Quero assinar, falo com quem?'))

        expect(conversation.reload).not_to be_resolved
        expect(CrmAiHandoff.where(conversation: conversation).count).to eq(1)
      end

      it 'lets the agent that received a transfer answer' do
        finance = create(:crm_ai_agent, account: account, name: 'Financeiro', routing_description: 'Boletos')
        agent.update!(role: 'triage')
        agent.routes.create!(target_agent: finance)
        transfer = { id: 't1', name: 'transfer_to_agent', arguments: { 'agent_id' => finance.id.to_s, 'summary' => 'Boleto' } }
        allow(client).to receive(:chat).and_return(success('Roteador.', tool_calls: [win_call, transfer]),
                                                   success('Seu boleto vence dia 10.'))

        respond_with_funnel_events(customer_says('Fechei, cadê o boleto?'))

        expect(conversation.reload).not_to be_resolved
        expect(conversation.messages.outgoing.where(private: false, sender: finance.agent_bot).pluck(:content))
          .to eq(['Seu boleto vence dia 10.'])
      end
    end
  end

  describe 'promises without the tool' do
    it 'passes the conversation to the team, with that same text, when the AI says a person comes but calls no tool' do
      message = customer_says('Quero saber os benefícios da filiação')
      allow(client).to receive(:chat).and_return(success('Vou conectá-lo com um de nossos atendentes… Um momento.'))

      respond(message)

      expect(CrmAiHandoff.last).to have_attributes(status: 'open', reason: 'requested_by_ai', summary: be_present)
      expect(ai_rows).to be_empty
      expect(CrmOutboundMessage.where(conversation: conversation, source_type: 'ai_handoff').pluck(:status, :source_id))
        .to eq([['sent', message.id]])
      expect(bot_replies.pluck(:content)).to eq(['Vou conectá-lo com um de nossos atendentes… Um momento.'])
      expect(CrmAiRun.last).to have_attributes(outcome: 'handoff')
    end

    it 'answers as usual when the text gives the information' do
      message = customer_says('Quero saber os benefícios da filiação')
      allow(client).to receive(:chat).and_return(success('A filiação dá desconto em consultas.'))

      respond(message)

      expect(CrmAiHandoff.count).to eq(0)
      expect(bot_replies.pluck(:content)).to eq(['A filiação dá desconto em consultas.'])
    end

    it 'tells the model not to promise a person without the tool' do
      message = customer_says('Oi')
      allow(client).to receive(:chat).and_return(success('Olá!'))

      respond(message)

      expect(client).to have_received(:chat).with(hash_including(system: a_string_including(Crm::AiAgents::Prompt::PROMISE_RULE)))
    end
  end

  it 'reads the guidance the team left in the conversation' do
    person = create(:user, account: account, name: 'Ana Teste')
    Crm::AiAgents::Guidance.new(conversation: conversation, user: person, text: 'O prazo de entrega é 5 dias úteis.').perform(answer: false)
    message = customer_says('Qual o prazo?')
    allow(client).to receive(:chat).and_return(success('O prazo é de 5 dias úteis.'))

    respond(message)

    expect(client).to have_received(:chat).with(
      hash_including(system: a_string_including("## Guidance from your team for this conversation\n",
                                                '- O prazo de entrega é 5 dias úteis.'))
    )
    expect(client).to have_received(:chat).with(hash_including(system: satisfy { |text| text.exclude?('Ana Teste') }))
  end
end
