require 'rails_helper'

# The router of an inbox inside the turn of the AI (Crm::AiAgents::Responder).
RSpec.describe Crm::AiAgents::RouterTurn do
  include ActiveJob::TestHelper

  let(:account) { create(:account, locale: 'pt_BR') }
  let(:inbox) { create(:inbox, account: account) }
  let(:sales) { create(:crm_ai_agent, account: account, name: 'Vendas') }
  let(:finance) { create(:crm_ai_agent, account: account, name: 'Financeiro') }
  let(:router) do
    create(:crm_ai_router, agent: finance, account: account, name: 'Recepção', fallback_agent: sales, enabled: true).tap do |item|
      item.intents.create!(crm_ai_agent: sales, name: 'Vendas', description: 'Compras', position: 1)
    end
  end
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:sorter) { instance_double(Crm::Ai::Client) }
  let(:writer) { instance_double(Crm::Ai::Client) }
  let(:run) { CrmAiRun.order(:id).last }
  let(:step) { run.steps.find { |item| item['type'] == 'router' } }

  before do
    router.crm_ai_router_inboxes.create!(inbox: inbox)
    allow(Crm::Ai::Client).to receive(:new) { |**options| options[:feature] == 'router' ? sorter : writer }
    allow(writer).to receive(:chat).and_return(success('Claro!'))
  end

  def success(content, tool_calls: [])
    Crm::Ai::Result.success(content: content, tool_calls: tool_calls, usage: nil)
  end

  def sorted(intent, confidence = 0.9)
    allow(sorter).to receive(:chat).and_return(success({ intent: intent, confidence: confidence }.to_json))
  end

  def customer_says(text, media: nil)
    message = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming,
                               sender: conversation.contact, content: text)
    attach(message, *media) if media
    perform_enqueued_jobs(only: Crm::OutboundDeliveryJob) { Crm::AiAgents::Responder.new(message).perform }
  end

  def attach(message, type, bytes)
    message.attachments.new(account_id: account.id, file_type: type).tap do |attachment|
      attachment.file.attach(io: StringIO.new(bytes), filename: 'arquivo')
      attachment.save!
    end
  end

  def to_customer
    conversation.messages.outgoing.where(private: false).order(:id).map { |message| [message.sender, message.content] }
  end

  def notes
    conversation.messages.where(private: true).pluck(:content)
  end

  def current
    CrmAiConversationAgent.find_by(conversation: conversation)
  end

  it 'gives the first message to the agent of its subject, and nothing from the router reaches the customer' do
    sorted(1)
    customer_says('Quero meu boleto')

    expect(to_customer).to eq([[finance.agent_bot, 'Claro!']])
    expect(notes).to be_empty
    expect(current).to have_attributes(crm_ai_agent: finance, crm_ai_router_intent: router.intents.first, passed_on_purpose: false)
    expect(run).to have_attributes(crm_ai_agent: finance, outcome: 'replied', problem: nil)
    expect(step).to include('router' => 'Recepção', 'intent' => 'Financeiro', 'confidence' => 90, 'agent' => 'Financeiro', 'reason' => 'chosen')
    expect(run.steps.to_json).not_to include('boleto')
  end

  it 'lets the fallback agent answer in doubt, without choosing a subject' do
    sorted(1, 0.59)
    customer_says('Oi')

    expect(to_customer).to eq([[sales.agent_bot, 'Claro!']])
    expect(step).to include('reason' => 'low_confidence', 'confidence' => 59, 'agent' => 'Vendas')
    expect(current).to have_attributes(crm_ai_agent: sales, crm_ai_router_intent: nil)
  end

  it 'moves the conversation only with another subject and enough confidence, in silence, and the new agent knows where it came from' do
    sorted(1)
    customer_says('Quero meu boleto')
    sorted(2, 0.3)
    customer_says('E aí?')
    sorted(0)
    customer_says('Obrigado')
    expect(current.crm_ai_agent).to eq(finance)

    sorted(2)
    customer_says('Agora quero comprar mais um')

    expect(to_customer.map(&:first)).to eq(([finance.agent_bot] * 3) + [sales.agent_bot])
    expect(notes).to eq(['O roteador Recepção passou esta conversa de Financeiro para Vendas. Assunto: Vendas.'])
    expect(step).to include('reason' => 'switched')
    expect(writer).to have_received(:chat).with(hash_including(system: a_string_including('This conversation was with Financeiro until now'))).once
  end

  it 'sends its fixed text only when the agent changes' do
    router.update!(switch_message: 'Um momento, vou te passar para o setor certo.')
    sorted(1)
    customer_says('Quero meu boleto')
    sorted(2)
    customer_says('Quero comprar')

    expect(to_customer.map(&:last)).to eq(['Claro!', 'Um momento, vou te passar para o setor certo.', 'Claro!'])
    expect(CrmOutboundMessage.where(source_type: 'ai_router').pluck(:sender_id)).to eq([sales.agent_bot_id])
  end

  it 'passes spam and robots to the team in silence, and a robot that repeats itself without sorting it again', :aggregate_failures do
    router.update!(switch_message: 'Vou te passar para o setor certo.')
    sorted(1)
    spam = { id: '1', name: 'handoff', arguments: { 'reason' => 'possible_spam', 'summary' => 'Propaganda' } }
    allow(writer).to receive(:chat).and_return(success('Claro!'), success('Claro!'), success('Claro!'),
                                               success('Obrigado!', tool_calls: [spam]))
    4.times { customer_says('Digite 1 para vendas ou 2 para suporte') }

    expect(CrmAiHandoff.last).to have_attributes(reason: 'possible_bot', crm_ai_agent_id: finance.id)
    expect(sorter).to have_received(:chat).exactly(3).times
    expect(to_customer.map(&:last)).to eq(['Claro!'] * 3)

    travel 1.second
    CrmAiHandoff.last.release!
    travel 1.second
    customer_says('Compre seguidores')
    expect(CrmAiHandoff.last).to have_attributes(reason: 'possible_spam', status: 'open')
    expect(to_customer.size).to eq(3)
  end

  it 'goes on without the router when its call fails' do
    allow(sorter).to receive(:chat).and_return(Crm::Ai::Result.failure('timeout', usage: nil))
    customer_says('Oi')

    expect(to_customer).to eq([[sales.agent_bot, 'Claro!']])
    expect(run).to have_attributes(outcome: 'replied', problem: nil)
    expect(step).to include('reason' => 'failed', 'error' => 'timeout')
  end

  it 'never sends a conversation to an agent that is off' do
    finance.update!(enabled: false)
    sorted(1)
    customer_says('Quero meu boleto')

    expect(to_customer).to eq([[sales.agent_bot, 'Claro!']])
    expect(step).to include('reason' => 'agent_off')
  end

  it 'does not undo what an agent passed on purpose, until a person gives the conversation back' do
    sales.routes.create!(target_agent: finance)
    sorted(2)
    allow(writer).to receive(:chat).and_return(
      success('',
              tool_calls: [{ id: '1', name: 'transfer_to_agent', arguments: { agent_id: finance.id.to_s, summary: 'Boleto' } }]), success('Claro!')
    )
    customer_says('Oi')
    expect(current).to have_attributes(crm_ai_agent: finance, passed_on_purpose: true)

    customer_says('Quero comprar')
    expect(to_customer.map(&:first)).to eq([finance.agent_bot] * 2)
    expect(step).to include('reason' => 'passed')
    expect(sorter).to have_received(:chat).once

    create(:crm_ai_handoff, account: account, conversation: conversation).release!
    customer_says('Quero comprar')
    expect(current.crm_ai_agent).to eq(sales)
  end

  it 'answers nothing while the router is off' do
    router.update!(enabled: false)

    expect { customer_says('Oi') }.not_to change(CrmAiRun, :count)
    expect(to_customer).to be_empty
  end

  it 'is not used when a person took the conversation while it was sorting' do
    allow(sorter).to receive(:chat) do
      conversation.update!(assignee: create(:user, account: account).tap { |user| create(:inbox_member, inbox: inbox, user: user) })
      success('{"intent": 1, "confidence": 1}')
    end
    customer_says('Oi')

    expect(to_customer).to be_empty
    expect(run).to have_attributes(outcome: 'not_used')
    expect(current).to be_nil
  end

  describe 'destination of the intent' do
    let(:funnel) { create(:crm_funnel, :with_stages, account: account, name: 'Cobrança') }
    let(:first_stage) { funnel.stages.first }
    let(:second_stage) { funnel.stages.second }
    let(:card) { CrmTask.find_by(conversation: conversation, funnel: funnel) }

    before { router.intents.first.update!(destination_stage: second_stage) }

    it 'takes the card to the stage of the intent before the agent answers' do
      allow(writer).to receive(:chat) do
        expect(card.stage).to eq(second_stage)
        success('Claro!')
      end
      sorted(1)
      customer_says('Quero meu boleto')

      expect(to_customer).to eq([[finance.agent_bot, 'Claro!']])
      expect(run.steps.pluck('type')).to eq(%w[router destination context model reply])
      expect(run.steps.find { |item| item['type'] == 'destination' }).to include('result' => 'created', 'stage' => 'Cobrança › Em andamento')
    end

    it 'does not move the card again at each message of the same subject, so a person can move it back' do
      sorted(1)
      customer_says('Quero meu boleto')
      card.place!(first_stage, 0)
      customer_says('E a segunda via?')

      expect(card.reload.stage).to eq(first_stage)
      expect(run.steps.pluck('type')).not_to include('destination')
    end

    it 'never takes a card back' do
      router.intents.first.update!(destination_stage: first_stage)
      create(:crm_task, funnel: funnel, stage: second_stage, conversation: conversation)
      sorted(1)
      customer_says('Quero meu boleto')

      expect(card.reload.stage).to eq(second_stage)
      expect(run.steps.find { |item| item['type'] == 'destination' }).to include('result' => 'ahead')
    end

    it 'answers anyway when the card cannot be written' do
      allow_any_instance_of(CrmTask).to receive(:place!).and_raise(ActiveRecord::StatementInvalid) # rubocop:disable RSpec/AnyInstance
      sorted(1)
      customer_says('Quero meu boleto')

      expect(to_customer).to eq([[finance.agent_bot, 'Claro!']])
      expect(run.steps.find { |item| item['type'] == 'destination' }).to include('result' => 'failed')
    end

    it 'does nothing in doubt' do
      sorted(1, 0.3)
      customer_says('Oi')

      expect(card).to be_nil
    end
  end

  describe 'audios and photos' do
    let(:transcriber) { instance_double(Crm::Ai::Transcriber) }
    let(:audio) { [:audio, file_fixture('audio/tone.ogg').binread] }

    before { allow(Crm::Ai::Transcriber).to receive(:new).and_return(transcriber) }

    it 'sorts what the customer says in an audio, even for an agent that does not hear audios' do
      sales.update!(hear_audio: true)
      allow(transcriber).to receive(:call).and_return(success('Quero meu boleto'))
      sorted(1)
      customer_says(nil, media: audio)

      expect(sorter).to have_received(:chat).with(hash_including(prompt: include('Quero meu boleto')))
      expect(to_customer).to eq([[finance.agent_bot, 'Claro!']])
      expect(run.steps.pluck('type')).to eq(%w[audio router context model reply])
    end

    it 'calls a person when the audio cannot be heard, without asking the router' do
      sales.update!(hear_audio: true)
      allow(transcriber).to receive(:call).and_return(Crm::Ai::Result.failure('timeout', usage: nil))
      allow(sorter).to receive(:chat)
      customer_says(nil, media: audio)

      expect(sorter).not_to have_received(:chat)
      expect(run).to have_attributes(outcome: 'handoff', crm_ai_agent: sales)
    end

    it 'has nothing to sort in a photo alone: the agent in charge stays' do
      sales.update!(see_images: true)
      allow(sorter).to receive(:chat)
      customer_says(nil, media: [:image, KnowledgeFileHelpers::PNG])

      expect(sorter).not_to have_received(:chat)
      expect(to_customer).to eq([[sales.agent_bot, 'Claro!']])
      expect(step).to include('reason' => 'no_intent', 'agent' => 'Vendas')
    end
  end
end
