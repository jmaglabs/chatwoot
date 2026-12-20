require 'rails_helper'

RSpec.describe Crm::AiAgents::HandoffChoice do
  let(:account) { create(:account, locale: 'pt_BR') }
  let(:agent) { create(:crm_ai_agent, account: account, capabilities: capabilities) }
  let(:capabilities) { %w[handoff open_case] }
  let(:conversation) { create(:conversation, account: account) }
  let(:actions) { Crm::AiAgents::Actions.new(agent: agent, conversation: conversation) }
  let(:checking) { 'Vou confirmar essa informação e já te retorno.' }

  def handoff(reason, summary: 'Quer saber o prazo; não está na base.', question: 'Qual é o prazo de entrega?')
    { id: 'h1', name: 'handoff', arguments: { 'reason' => reason, 'summary' => summary, 'question' => question } }
  end

  def choose(tool_calls, customer_text: 'Qual é o prazo de entrega?', content: 'Vou chamar um atendente.')
    result = Crm::Ai::Result.success(content: content, tool_calls: tool_calls, usage: nil)
    described_class.new(agent: agent, actions: actions, customer_text: customer_text).apply(result)
  end

  describe '.asked_for_person?' do
    it 'finds a request for a person, without accents or case' do
      ['Quero falar com um ATENDENTE', 'tem algum humano aí?', 'Posso falar com alguém?', 'quero uma pessoa de verdade',
       'Can I talk to someone?', 'I want a human', 'Quiero hablar con una persona', 'Pode chamar alguém?',
       'me passa pra uma pessoa', 'Quero falar com a Joana', 'Can you get someone?'].each do |text|
        expect(described_class.asked_for_person?(text)).to be(true), text
      end
    end

    it 'does not take a question about a subject for a request for a person' do
      ['Quais os benefícios dos advogados?', 'Qual o horário?', 'Direitos humanos', 'Pessoa jurídica paga quanto?',
       'Alguém sabe se abrem sábado?', 'Quero falar com a IA mesmo', 'Vou passar o endereço'].each do |text|
        expect(described_class.asked_for_person?(text)).to be(false), text
      end
    end

    it 'does not take someone of the customer for a person of the team' do
      ['Quero falar com a minha esposa', 'Vou falar com a minha esposa e volto', 'Preciso conversar com o meu marido antes',
       'Vou falar com o meu sócio e te retorno', 'Tenho que falar com a mãe dele', 'vou conversar com o MEU CONTADOR'].each do |text|
        expect(described_class.asked_for_person?(text)).to be(false), text
      end
    end
  end

  it 'turns a doubt into a case with the confirm text' do
    chosen = choose([handoff('requested_by_ai')])

    expect(chosen.content).to eq(checking)
    expect(chosen.tool_calls).to eq([{ id: 'handoff_choice_open_case', name: 'open_case',
                                       arguments: { 'title' => 'Qual é o prazo de entrega?',
                                                    'details' => 'Quer saber o prazo; não está na base.',
                                                    'question' => 'Qual é o prazo de entrega?' } }])
  end

  it 'falls back to the summary and to what the customer wrote for the case text' do
    chosen = choose([handoff('no_information', summary: '', question: '')], customer_text: 'Vocês entregam no sábado?')

    expect(chosen.tool_calls.first[:arguments]).to include('title' => 'Vocês entregam no sábado?', 'details' => 'Vocês entregam no sábado?')
  end

  it 'only drops the handoff when the model also called the case tool, keeping the other calls' do
    case_call = { id: 'o1', name: 'open_case', arguments: { 'title' => 'Prazo', 'details' => 'Prazo de entrega' } }
    chosen = choose([handoff('no_information'), case_call])

    expect(chosen.content).to eq(checking)
    expect(chosen.tool_calls).to eq([case_call])
  end

  it 'keeps the handoff for a person, a matter that needs one, or a customer who asked for one' do
    expect(choose([handoff('customer_asked')]).tool_calls.first[:name]).to eq('handoff')
    expect(choose([handoff('needs_person')]).tool_calls.first[:name]).to eq('handoff')
    kept = choose([handoff('requested_by_ai')], customer_text: "Qual o prazo?\nQuero falar com um atendente")
    expect(kept.tool_calls.first[:arguments]['reason']).to eq('requested_by_ai')
    expect(kept.content).to eq('Vou chamar um atendente.')
  end

  context 'without the case tool' do
    let(:capabilities) { %w[handoff] }

    it 'keeps the handoff with the reason no_information, so the customer reads the confirm text' do
      chosen = choose([handoff('requested_by_ai')])

      expect(chosen.tool_calls.map { |call| [call[:name], call[:arguments]['reason']] }).to eq([%w[handoff no_information]])
      expect(Crm::AiAgents::HandoffTool.customer_message(agent.tap { |item| item.handoff_message = 'Vou chamar um atendente.' },
                                                         'no_information')).to eq(checking)
    end
  end

  it 'keeps the handoff when the open case cannot take notes' do
    SupportCase.create!(conversation: conversation, title: 'Prazo', details: 'Prazo', waiting_on: SupportCase::WAITING_DELIVERY)

    expect(choose([handoff('requested_by_ai')]).tool_calls.map { |call| call[:arguments]['reason'] }).to eq(['no_information'])
  end

  it 'leaves results without a handoff and failed results untouched' do
    reply = Crm::Ai::Result.success(content: 'O prazo é 3 dias.', tool_calls: [], usage: nil)
    failed = Crm::Ai::Result.failure('timeout', usage: nil)
    choice = described_class.new(agent: agent, actions: actions, customer_text: 'Prazo?')

    expect(choice.apply(reply)).to be(reply)
    expect(choice.apply(failed)).to be(failed)
  end
end
