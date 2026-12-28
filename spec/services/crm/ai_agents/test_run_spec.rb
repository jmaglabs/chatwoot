# frozen_string_literal: true

require 'rails_helper'

RSpec::Matchers.define_negated_matcher :exclude, :include

RSpec.describe Crm::AiAgents::TestRun do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:agent) { create(:crm_ai_agent, account: account, instructions: 'Publicadas', handoff_message: 'Vou chamar alguém.') }
  let(:client) { instance_double(Crm::Ai::Client) }
  let(:usage) { create(:crm_ai_usage, account: account, feature: 'test', input_tokens: 10, output_tokens: 5, cost_cents: 0.2, latency_ms: 900) }
  let(:question) { [{ role: 'user', content: 'Qual o horário?' }] }

  before do
    CrmAiAgentInbox.create!(crm_ai_agent: agent, inbox: inbox)
    allow(Crm::Ai::Client).to receive(:new).and_return(client)
  end

  def answer(content: 'Das 9h às 18h.', tool_calls: [])
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: content, tool_calls: tool_calls, usage: usage))
  end

  def run(**)
    described_class.new(agent: agent, messages: question, **).perform
  end

  it 'answers with what is on the form, as a test, and changes nothing' do
    answer
    before = [Message, Conversation, CrmOutboundMessage, CrmAiHandoff, CrmTask, SupportCase, CrmAiActionEvent].map(&:count)

    result = run(config: { 'instructions' => 'Do formulário' })

    expect(result).to include(reply: 'Das 9h às 18h.', agent_id: agent.id, handoff: nil, actions: [], input_tokens: 10, output_tokens: 5,
                              cost_cents: 0.2, latency_ms: 900)
    expect(Crm::Ai::Client).to have_received(:new).with(hash_including(feature: 'test', source: agent))
    expect(client).to have_received(:chat).with(hash_including(system: include('Do formulário').and(exclude('Publicadas'))))
    expect(agent.reload.instructions).to eq('Publicadas')
    expect([Message, Conversation, CrmOutboundMessage, CrmAiHandoff, CrmTask, SupportCase, CrmAiActionEvent].map(&:count)).to eq(before)
  end

  it 'reads what the form chose of the knowledge base, not what is published' do
    chosen = create(:crm_knowledge_item, account: account, title: 'Frete', content: 'Frete grátis.')
    create(:crm_knowledge_item, account: account, title: 'Troca', content: 'Troca em 30 dias.')
    answer

    run(config: { 'knowledge_scope' => 'selected', 'knowledge_item_ids' => [chosen.id] })
    expect(client).to have_received(:chat).with(hash_including(system: include('Frete grátis.').and(exclude('Troca em'))))
    expect(agent.reload.knowledge_scope).to eq('all')
  end

  it 'tells what the customer would read when the answer is not in the base' do
    agent.update!(handoff_message: nil)
    answer(tool_calls: [{ id: '1', name: 'handoff', arguments: { 'reason' => 'no_information', 'summary' => 'Preço' } }])

    expect(run[:handoff]).to include(reason: 'requested_by_ai', message: "I'll confirm this information and get back to you shortly.")
  end

  it 'shows a case and the confirm text when the agent with cases calls a handoff because it does not know' do
    answer(tool_calls: [{ id: '1', name: 'handoff', arguments: { 'reason' => 'no_information', 'summary' => 'Preço do plano',
                                                                 'question' => 'Quanto custa o plano?' } }])

    result = run(config: { 'capabilities' => %w[handoff open_case] })

    expect(result).to include(handoff: nil, reply: "I'll confirm this information and get back to you shortly.",
                              actions: [{ action: 'open_case', detail: 'Quanto custa o plano?: Preço do plano', valid: true }])
  end

  it 'describes the actions without doing them' do
    funnel = create(:crm_funnel, account: account, name: 'Vendas')
    stage = create(:crm_funnel_stage, funnel: funnel, name: 'Proposta')
    CrmFunnelInbox.create!(funnel: funnel, inbox: inbox)
    answer(tool_calls: [{ id: '1', name: 'move_card', arguments: { 'stage_id' => stage.id.to_s } },
                        { id: '2', name: 'move_card', arguments: { 'stage_id' => '0' } },
                        { id: '3', name: 'open_case', arguments: { 'title' => 'Defeito', 'details' => 'Não liga' } }])

    result = run(config: { 'capabilities' => %w[move_card open_case] })

    expect(result[:actions]).to eq([{ action: 'move_card', detail: 'Vendas > Proposta', valid: true },
                                    { action: 'move_card', detail: nil, valid: false },
                                    { action: 'open_case', detail: 'Defeito: Não liga', valid: true }])
    expect([CrmTask.count, SupportCase.count]).to eq([0, 0])
  end

  it 'never reads a case or a follow-up of a real conversation' do
    conversation = create(:conversation, account: account, inbox: inbox)
    SupportCase.create!(conversation: conversation, title: 'Caso de outro cliente', details: 'Detalhes', waiting_on: SupportCase::WAITING_CUSTOMER)
    answer

    run(config: { 'capabilities' => %w[open_case] })

    expect(client).to have_received(:chat).with(hash_including(system: exclude('Caso de outro cliente')))
  end

  it 'tells the handoff and what the customer would read' do
    answer(tool_calls: [{ id: '1', name: 'handoff', arguments: { 'reason' => 'customer_asked', 'summary' => 'Quer uma pessoa' } }])

    expect(run).to include(reply: nil, handoff: { reason: 'customer_asked', summary: 'Quer uma pessoa', message: 'Vou chamar alguém.' })
  end

  describe 'with tools of other systems on the form' do
    include_context 'with CRM AI account key encryption'

    let(:lookup) { create(:crm_ai_tool, account: account, name: 'Consultar pedido') }
    let(:cancel) { create(:crm_ai_tool, :action, account: account, name: 'Cancelar pedido') }
    let(:config) { { 'tool_choices' => [{ 'tool_id' => lookup.id, 'mode' => 'read' }, { 'tool_id' => cancel.id, 'mode' => 'action' }] } }

    before do
      allow(Resolv).to receive(:getaddresses).and_call_original
      allow(Resolv).to receive(:getaddresses).with('api.example.com').and_return(['93.184.216.34'])
    end

    def model_calls_tools(answer)
      allow(client).to receive(:chat) do |args|
        args[:tools].select { |item| item.respond_to?(:record) }.each { |item| item.execute(order_id: 'A1') }
        Crm::Ai::Result.success(content: answer, tool_calls: [], usage: usage)
      end
    end

    it 'looks things up for real, never runs an action and reports the tool steps' do
      lookup_stub = stub_request(:get, 'https://api.example.com/orders/A1').to_return(status: 200, body: '{}',
                                                                                      headers: { 'Content-Type' => 'application/json' })
      model_calls_tools('Seu pedido foi enviado.')

      result = run(config: config)

      expect(result).to include(reply: 'Seu pedido foi enviado.', handoff: nil, error: nil)
      expect(result[:tools]).to match([a_hash_including(tool: 'Consultar pedido', status: 'ok'),
                                       a_hash_including(tool: 'Cancelar pedido', mode: 'action', status: 'simulated')])
      expect(lookup_stub).to have_been_requested
      expect(a_request(:post, /cancel/)).not_to have_been_made
      expect(agent.reload.tool_choices).to eq([])
    end

    it 'tells that a person would take over when a tool fails' do
      stub_request(:get, 'https://api.example.com/orders/A1').to_timeout
      model_calls_tools('Chega amanhã!')

      expect(run(config: config)).to include(reply: nil, error: 'tool_failed',
                                             handoff: include(reason: 'tool_failed', message: 'Vou chamar alguém.'))
    end
  end

  it 'passes to another agent, which answers with its published configuration' do
    target = create(:crm_ai_agent, account: account, name: 'Financeiro', instructions: 'Só finanças')
    off = create(:crm_ai_agent, account: account, name: 'Parado', enabled: false)
    config = { 'route_agent_ids' => [target.id, off.id] }
    answer(tool_calls: [{ id: '1', name: 'transfer_to_agent', arguments: { 'agent_id' => target.id.to_s, 'summary' => 'Boleto' } }])

    expect(run(config: config)).to include(transfer: { agent_id: target.id, agent_name: 'Financeiro', summary: 'Boleto' })
    expect(client).to have_received(:chat).with(hash_including(system: include('Financeiro').and(exclude('Parado'))))

    answer(content: 'Segue o boleto.')
    expect(run(config: config, answering_id: target.id, transfers: 1)).to include(agent_id: target.id, reply: 'Segue o boleto.')
    expect(client).to have_received(:chat).with(hash_including(system: include('Só finanças')))
  end

  it 'ignores an agent that could not receive the conversation' do
    other = create(:crm_ai_agent, account: account)
    answer

    expect(run(answering_id: other.id)).to include(agent_id: agent.id)
  end

  it 'says why there was no answer' do
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.blocked(:provider_missing, usage: usage))
    expect(run).to include(error: :provider_missing, handoff: include(reason: 'ai_unavailable'))

    answer(content: '')
    expect(run).to include(error: 'empty_reply', reply: nil)
  end

  it 'has no limit of answers, whatever the old number of the inbox' do
    inbox.update!(ai_reply_limit: 1)
    answer
    messages = Array.new(14) { |index| [{ role: 'user', content: "Pergunta #{index}" }, { role: 'assistant', content: 'Claro!' }] }.flatten

    result = described_class.new(agent: agent, messages: messages + question).perform

    expect(result).to include(reply: 'Das 9h às 18h.', handoff: nil)
    expect(result).not_to have_key(:reply_limit)
  end

  it 'shows spam and another robot going to the team in silence, with nothing else done' do
    agent.update!(capabilities: %w[handoff open_case])
    account.enable_features!('support_cases')
    %w[possible_spam possible_bot].each do |reason|
      answer(content: 'Obrigado pelo contato!', tool_calls: [
               { id: '1', name: 'open_case', arguments: { 'subject' => 'Oferta', 'description' => 'Vende seguidores' } },
               { id: '2', name: 'handoff', arguments: { 'reason' => reason, 'summary' => 'Vende seguidores' } }
             ])

      expect(run).to include(reply: nil, handoff: { reason: reason, summary: 'Vende seguidores', message: nil }, actions: [])
    end
  end

  it 'notices a robot that repeats itself without calling the provider' do
    allow(client).to receive(:chat)
    menu = { role: 'user', content: 'Digite 1 para vendas ou 2 para suporte' }
    messages = [menu, { role: 'assistant', content: 'Quero falar de vendas.' }] * 5

    result = described_class.new(agent: agent, messages: messages + [menu]).perform

    expect(result).to include(reply: nil, handoff: include(reason: 'possible_bot', message: nil))
    expect(result[:handoff][:summary]).to include('6')
    expect(client).not_to have_received(:chat)
  end

  it 'needs a customer message at the end' do
    expect { described_class.new(agent: agent, messages: [{ role: 'user', content: ' ' }]) }.to raise_error(described_class::InvalidConversation)
  end
end
