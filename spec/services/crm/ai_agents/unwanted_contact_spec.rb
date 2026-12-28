require 'rails_helper'

# Spam and other robots: the AI passes them to the team and sends them nothing.
RSpec.describe Crm::AiAgents::UnwantedContact do
  include ActiveJob::TestHelper

  let(:account) { create(:account, locale: 'pt_BR') }
  let(:inbox) { create(:inbox, account: account) }
  let(:person) { create(:user, account: account, role: :agent) }
  let!(:agent) do
    create(:crm_ai_agent, account: account, name: 'Luna', instructions: 'Seja cordial.', handoff_message: 'Vou chamar uma pessoa.').tap do |item|
      item.crm_ai_agent_inboxes.create!(inbox: inbox)
    end
  end
  let(:conversation) { create(:conversation, account: account, inbox: inbox, status: :pending) }
  let(:client) { instance_double(Crm::Ai::Client) }
  let(:handoff) { CrmAiHandoff.where(conversation: conversation).last }
  let(:prompts) { [] }
  let(:menu) { 'Olá! Digite 1 para Vendas, 2 para Suporte ou 3 para Financeiro.' }

  before do
    create(:inbox_member, inbox: inbox, user: person)
    allow(Crm::Ai::Client).to receive(:new).and_return(client)
    allow(client).to receive(:chat) do |**args|
      prompts << args[:system]
      success('Como posso ajudar?')
    end
  end

  def success(content, tool_calls: [])
    Crm::Ai::Result.success(content: content, tool_calls: tool_calls, usage: nil)
  end

  def suspects(reason, *other_calls, content: 'Obrigado pelo contato!')
    call = { id: '1', name: 'handoff', arguments: { 'reason' => reason, 'summary' => 'Ofereceu seguidores no Instagram.', 'question' => 'Quer?' } }
    allow(client).to receive(:chat).and_return(success(content, tool_calls: [*other_calls, call]))
  end

  def contact_says(text)
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming,
                     sender: conversation.contact, content: text)
  end

  def respond(message)
    perform_enqueued_jobs(only: Crm::OutboundDeliveryJob) { Crm::AiAgents::Responder.new(message).perform }
  end

  def sent
    conversation.messages.where(private: false, message_type: %i[outgoing template])
  end

  # Talks for some rounds: our answer and, seconds later, the contact.
  def talk(texts, seconds:)
    texts.each do |text|
      respond(contact_says(text))
      travel seconds.seconds
    end
  end

  it 'never stops because of how many answers the conversation had, whatever the old limit was', :aggregate_failures do
    inbox.update!(ai_reply_limit: 1)
    now = Time.current
    rows = Array.new(205) do |index|
      { account_id: account.id, conversation_id: conversation.id, inbox_id: inbox.id, source_type: 'ai_agent', source_id: 900_000 + index,
        sender_type: 'AgentBot', sender_id: agent.agent_bot_id, content: "Resposta #{index}", status: 'sent', scheduled_at: now - 1.hour,
        created_at: now - 1.hour, updated_at: now - 1.hour }
    end
    CrmOutboundMessage.insert_all!(rows) # rubocop:disable Rails/SkipsModelValidations

    talk(['E o frete?', 'E o prazo?', 'Tem em azul?'], seconds: 30)

    expect(sent.count).to eq(3)
    expect(CrmAiHandoff.where(conversation: conversation)).to be_empty
  end

  it 'tells every agent what spam and a robot are, without changing its instructions' do
    respond(contact_says('Oi'))

    expect(prompts.last).to include('Seja cordial.', described_class::RULES, 'When you are in doubt, it is a customer')
    expect(prompts.last).not_to include('already checked this conversation')
  end

  %w[possible_spam possible_bot].each do |reason|
    it "passes #{reason} to the team with what led to it, and sends nothing", :aggregate_failures do
      message = contact_says('Ganhe 10 mil seguidores hoje! Clique no link.')
      open_case = { id: '0', name: 'open_case', arguments: { 'subject' => 'Oferta', 'description' => 'Seguidores' } }
      agent.update!(capabilities: %w[handoff open_case])
      suspects(reason, open_case)

      expect { respond(message) }.not_to change(SupportCase, :count)

      expect(handoff).to have_attributes(reason: reason, status: 'open', summary: 'Ofereceu seguidores no Instagram.', pending_question: nil,
                                         crm_ai_agent_id: agent.id)
      expect(sent).to be_empty
      expect(CrmOutboundMessage.where(conversation: conversation)).to be_empty
      expect(conversation.reload).to be_open
      expect(conversation.messages.where(private: true).last.content).to include('Ofereceu seguidores')
      expect(CrmAiRun.last).to have_attributes(outcome: 'handoff', ending_reason: reason, problem: nil)

      respond(contact_says('Última chance!'))
      expect(client).to have_received(:chat).once
      expect(sent).to be_empty
    end
  end

  it 'sends not even the away message of the team' do
    inbox.update!(auto_reply_settings: { away_now: true, away_message: 'Voltamos amanhã.' })
    suspects('possible_bot')

    respond(contact_says(menu))

    expect(handoff.reason).to eq('possible_bot')
    expect(sent).to be_empty
  end

  it 'keeps the automatic messages of the inbox and the running follow-ups away from the contact' do
    flow = create(:crm_followup_flow, :active, account: account, steps: [{ 'id' => 'a', 'type' => 'send_message', 'content' => 'Ainda aí?' }])
    run = create(:crm_followup_run, flow: flow, conversation: conversation, cursor: { 'step_id' => flow.graph.first_step_id })
    travel 1.second
    suspects('possible_spam')
    respond(contact_says('Promoção imperdível'))
    inbox.update!(greeting_enabled: true, greeting_message: 'Bem-vindo!')

    Crm::Followups::Runner.new(run).advance!(now: Time.current)
    MessageTemplates::HookExecutionService.new(message: contact_says('Compre já')).perform

    expect(run.reload).to have_attributes(status: 'cancelled', end_reason: 'unwanted_contact')
    expect(sent).to be_empty
  end

  describe 'two machines talking, without the model noticing' do
    it 'stops at the 4th quick repetition, without calling the model again and without a word', :aggregate_failures do
      talk([menu] * 4, seconds: 3)

      expect(client).to have_received(:chat).exactly(3).times
      expect(sent.count).to eq(3)
      expect(handoff).to have_attributes(reason: 'possible_bot', status: 'open', summary: a_string_including('4 vezes'))
    end

    it 'stops after 8 rounds of long texts that come at once' do
      texts = %w[boleto entrega frete garantia troca prazo horário endereço cadastro].map do |word|
        "Sobre #{word} #{word.reverse}, recebemos a sua solicitação e vamos responder #{word * 2}"
      end
      talk(texts, seconds: 2)

      expect(client).to have_received(:chat).exactly(8).times
      expect(handoff).to have_attributes(reason: 'possible_bot', summary: a_string_including('8 vezes seguidas'))
      expect(sent.count).to eq(8)
    end

    it 'counts the whole conversation also after it goes to another agent' do
      specialist = create(:crm_ai_agent, account: account, name: 'Caixa')
      specialist.crm_ai_agent_inboxes.create!(inbox: inbox)
      talk([menu] * 2, seconds: 3)
      CrmAiConversationAgent.assign!(conversation, specialist)
      talk([menu] * 2, seconds: 3)

      expect(handoff).to have_attributes(reason: 'possible_bot', crm_ai_agent_id: specialist.id)
    end

    it 'leaves a person alone: short answers, a question asked again and one away message' do
      talk(['ok'] * 8, seconds: 2)
      talk(['Qual é o valor da mensalidade do plano família?'] * 4, seconds: 25)
      talk(['No momento não estamos disponíveis, mas responderemos assim que possível.'], seconds: 1)

      expect(CrmAiHandoff.where(conversation: conversation)).to be_empty
      expect(sent.count).to eq(13)
    end
  end

  describe 'after the team gives the conversation back' do
    it 'does not count the old signs again, but notices new ones', :aggregate_failures do
      talk([menu] * 4, seconds: 3)
      expect(handoff.reason).to eq('possible_bot')
      travel 1.minute
      handoff.release!
      travel 1.minute

      talk([menu] * 3, seconds: 3)
      expect(CrmAiHandoff.paused_for?(conversation)).to be(false)
      expect(prompts.last).to include('already checked this conversation', 'the last 3 message(s) of the contact')

      talk([menu], seconds: 3)
      expect(CrmAiHandoff.where(conversation: conversation).pluck(:reason, :status)).to eq([%w[possible_bot released], %w[possible_bot open]])
    end

    it 'says that nothing is new when the contact wrote nothing since' do
      suspects('possible_spam')
      respond(contact_says('Promoção'))
      travel 1.second
      handoff.release!

      expect(described_class.reviewed(conversation)).to include('wrote nothing since then')
    end

    it 'says nothing after any other handoff' do
      create(:crm_ai_handoff, account: account, conversation: conversation, reason: 'customer_asked', status: 'released', released_at: Time.current)

      expect(described_class.reviewed(conversation)).to be_nil
    end
  end

  it 'works with an agent that received the conversation from another' do
    sales = create(:crm_ai_agent, account: account, name: 'Vendas', routing_description: 'Compras', handoff_message: 'Um momento.')
    agent.update!(role: 'triage')
    agent.routes.create!(target_agent: sales)
    transfer = { id: 'c1', name: 'transfer_to_agent', arguments: { 'agent_id' => sales.id, 'summary' => 'Oferta' } }
    spam = { id: 'c2', name: 'handoff', arguments: { 'reason' => 'possible_spam', 'summary' => 'Propaganda' } }
    allow(client).to receive(:chat).and_return(success('', tool_calls: [transfer]), success('Oi', tool_calls: [spam]))

    respond(contact_says('Compre seguidores'))

    expect(handoff).to have_attributes(reason: 'possible_spam', crm_ai_agent_id: sales.id)
    expect(sent).to be_empty
  end
end
