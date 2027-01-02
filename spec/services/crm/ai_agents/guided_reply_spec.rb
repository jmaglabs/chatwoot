require 'rails_helper'

RSpec.describe Crm::AiAgents::GuidedReply do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:person) { create(:user, account: account, role: :agent, name: 'Ana Teste') }
  let!(:agent) do
    create(:crm_ai_agent, account: account, name: 'Luna').tap { |item| item.crm_ai_agent_inboxes.create!(inbox: inbox) }
  end
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:client) { instance_double(Crm::Ai::Client) }
  let(:bot) { agent.agent_bot }
  let(:guidance_text) { 'A filiação custa R$ 49,90 por mês e dá desconto em consultas.' }

  before do
    create(:inbox_member, inbox: inbox, user: person)
    allow(Crm::Ai::Client).to receive(:new).and_return(client)
    customer_says('Quero saber os benefícios da filiação')
  end

  def customer_says(text)
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming,
                     sender: conversation.contact, content: text)
  end

  def success(content, tool_calls: [])
    Crm::Ai::Result.success(content: content, tool_calls: tool_calls, usage: nil)
  end

  def note
    @note ||= Crm::AiAgents::Guidance.new(conversation: conversation, user: person, text: guidance_text).perform(answer: false).note
  end

  def run_it
    perform_enqueued_jobs(only: Crm::OutboundDeliveryJob) { described_class.new(note).perform }
  end

  def bot_replies
    conversation.messages.outgoing.where(private: false, sender: bot)
  end

  describe 'writing the message again from the guidance' do
    let(:guidance_text) do
      'Os benefícios incluem advogados, descontos em farmácias e seguro de vida. Confira todos em: https://exemplo.com/beneficios'
    end

    def chat_args
      allow(client).to receive(:chat).and_return(success('Sobre a sua pergunta dos benefícios: ...'))
      run_it
      args = nil
      expect(client).to have_received(:chat) { |**received| args = received }
      args
    end

    it 'gives the guidance as facts to write again, not as the message to send' do
      args = chat_args

      expect(args[:system]).to include("- #{guidance_text}", 'notes for you, not as a message to copy',
                                       'links, phone numbers and other data exactly as written',
                                       'never add facts, prices, deadlines or links that are not there')
      expect(args[:prompt]).to include('How to write it:', 'never repeat the text of your team word for word',
                                       'Go back to what the customer asked', 'Sobre a sua pergunta dos benefícios',
                                       'short list, one per line', 'End by offering more help or by saying the next step',
                                       'without quoting it')
      expect(args[:prompt]).not_to include(guidance_text)
      expect(args[:messages].map { |item| item[:content] }.join).not_to include(guidance_text)
    end

    it 'explains the items with the knowledge base and keeps the tone of the agent' do
      create(:crm_knowledge_item, account: account, title: 'Benefícios', content: 'Advogados: consulta jurídica sem custo.')
      agent.update!(instructions: 'Trate o cliente por você.')
      CrmAiSetting.for(account).update!(agent_tone: 'friendly', agent_language: 'pt-BR')
      args = chat_args

      expect(args[:system]).to include('Advogados: consulta jurídica sem custo.', 'Trate o cliente por você.',
                                       'with a friendly and warm tone')
      expect(args[:prompt]).to include('say in a few words what each one is when the knowledge base explains it')
    end

    it 'writes plain text on other channels' do
      expect(chat_args[:prompt]).to include(Crm::AiAgents::GuidanceWriting::PLAIN_FORMAT)
    end
  end

  it 'answers the customer right away, once, following the guidance' do
    allow(client).to receive(:chat).and_return(success('A filiação custa R$ 49,90 por mês e dá desconto em consultas.'))

    run_it
    run_it

    expect(bot_replies.pluck(:content)).to eq(['A filiação custa R$ 49,90 por mês e dá desconto em consultas.'])
    expect(client).to have_received(:chat).once.with(
      hash_including(messages: [{ role: 'user', content: 'Quero saber os benefícios da filiação' }],
                     prompt: a_string_starting_with(described_class::TURN),
                     system: a_string_including('## Guidance from your team for this conversation', "- #{guidance_text}",
                                                'exactly as written, without changing their meaning'))
    )
    run = CrmAiRun.find_by!(kind: CrmAiRun::GUIDANCE)
    expect(run).to have_attributes(outcome: 'replied', source_id: note.id, crm_ai_agent_id: agent.id)
  end

  it 'does not answer when the customer wrote after the guidance: that message gets the answer' do
    note
    customer_says('Olá')
    allow(client).to receive(:chat)

    run_it

    expect(client).not_to have_received(:chat)
    expect(bot_replies).to be_empty
  end

  it 'does not answer when a person has the conversation' do
    conversation.update!(assignee: person)
    allow(client).to receive(:chat)

    run_it

    expect(client).not_to have_received(:chat)
    expect(bot_replies).to be_empty
  end

  it 'drops the answer when a person took the conversation while the AI wrote' do
    allow(client).to receive(:chat) do
      conversation.update!(assignee: person)
      success('Resposta')
    end

    run_it

    expect(bot_replies).to be_empty
    expect(CrmAiRun.find_by!(kind: CrmAiRun::GUIDANCE).outcome).to eq('not_used')
  end

  it 'passes to the team when the AI promises a person without the tool' do
    allow(client).to receive(:chat).and_return(success('Vou te transferir para um atendente. Um momento.'))

    run_it

    handoff = CrmAiHandoff.last
    expect(handoff).to have_attributes(status: 'open', reason: 'requested_by_ai', summary: be_present)
    expect(CrmOutboundMessage.where(conversation: conversation, source_type: 'ai_handoff').pluck(:source_id)).to eq([note.id])
    expect(bot_replies.pluck(:content)).to eq(['Vou te transferir para um atendente. Um momento.'])
  end

  it 'keeps the summary of the AI in the note as text, with any image as a link' do
    summary = '![x](https://example.com/a.png) {{ contact.name }}'
    call = { id: 'c1', name: 'handoff', arguments: { 'reason' => 'requested_by_ai', 'summary' => summary } }
    allow(client).to receive(:chat).and_return(success('', tool_calls: [call]))

    run_it

    saved = conversation.messages.where(private: true).where('source_id LIKE ?', "#{Crm::AiAgents::NOTE_SOURCE_PREFIX}%").last
    expect(saved.content).to include('[x](https://example.com/a.png)', '{{ contact.name }}')
    expect(saved.content).not_to include('![')
  end

  it 'keeps the short question the AI wrote when it passes to the team' do
    call = { id: 'c1', name: 'handoff', arguments: { 'reason' => 'requested_by_ai', 'summary' => 'Ainda sem resposta.',
                                                     'question' => 'Tem desconto para aposentado?' } }
    allow(client).to receive(:chat).and_return(success('', tool_calls: [call]))

    run_it

    expect(CrmAiHandoff.last).to have_attributes(reason: 'requested_by_ai', pending_question: 'Tem desconto para aposentado?')
  end

  it 'opens a case instead of passing to the team when the agent has cases and still does not know' do
    account.update!(locale: 'pt_BR')
    agent.update!(capabilities: %w[handoff open_case])
    call = { id: 'c1', name: 'handoff', arguments: { 'reason' => 'no_information', 'summary' => 'Ainda sem resposta.',
                                                     'question' => 'Tem desconto para aposentado?' } }
    allow(client).to receive(:chat).and_return(success('', tool_calls: [call]))

    run_it

    expect(CrmAiHandoff.where(conversation: conversation)).to be_empty
    expect(SupportCase.find_by!(conversation: conversation)).to have_attributes(title: 'Tem desconto para aposentado?',
                                                                                pending_question: 'Tem desconto para aposentado?')
    expect(bot_replies.pluck(:content)).to eq(['Vou confirmar essa informação e já te retorno.'])
  end

  it 'passes to the team when the provider fails' do
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.failure('timeout', usage: nil))

    run_it

    expect(CrmAiHandoff.last).to have_attributes(status: 'open', reason: 'ai_unavailable')
  end

  it 'runs from the job only for a guidance note' do
    allow(client).to receive(:chat).and_return(success('Oi'))
    other = create(:message, account: account, inbox: inbox, conversation: conversation, private: true, message_type: :outgoing, content: 'x')

    Crm::AiAgents::GuidanceJob.perform_now(other.id)
    expect(client).not_to have_received(:chat)

    Crm::AiAgents::GuidanceJob.perform_now(note.id)
    expect(client).to have_received(:chat).once
  end
end
