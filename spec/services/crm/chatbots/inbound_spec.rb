require 'rails_helper'

RSpec.describe Crm::Chatbots::Inbound do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, status: :pending) }
  let(:keyword) { [{ 'type' => 'keyword', 'match' => 'contains', 'keywords' => ['preço'] }] }
  let(:flow) do
    { 'triggers' => keyword, 'start' => 'b1',
      'blocks' => [{ 'id' => 'b1', 'type' => 'question', 'text' => 'De qual produto?', 'answer_type' => 'text' }] }
  end
  let!(:chatbot) { create(:crm_chatbot, account: account, inbox: inbox, flow: flow) }

  def message(text, **attrs)
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, content: text, **attrs)
  end

  def arrive(text)
    message(text).tap { |item| described_class.new(item).perform }
  end

  def add_ai_agent
    create(:crm_ai_agent, account: account).crm_ai_agent_inboxes.create!(inbox: inbox)
  end

  it 'starts the chatbot whose keyword the customer wrote' do
    arrive('qual o preço?')
    expect(CrmChatbotRun.find_by!(conversation: conversation)).to have_attributes(chatbot: chatbot, status: 'waiting')
    expect(CrmOutboundMessage.find_by!(conversation: conversation)).to have_attributes(content: 'De qual produto?', source_type: 'chatbot')
  end

  it 'finds the keyword in any message of a burst, but not in an old one' do
    message('qual o preço?')
    arrive('do azul')
    expect(CrmChatbotRun.count).to eq(1)

    other = create(:conversation, account: account, inbox: inbox, status: :pending)
    create(:message, account: account, inbox: inbox, conversation: other, message_type: :incoming, content: 'preço', created_at: 1.hour.ago)
    last = create(:message, account: account, inbox: inbox, conversation: other, message_type: :incoming, content: 'oi')
    described_class.new(last).perform
    expect(CrmChatbotRun.where(conversation: other)).to be_empty
  end

  context 'when a chatbot is waiting for an answer and the customer taps the menu of the page' do
    let!(:plans) { create(:crm_chatbot, account: account, inbox: inbox, name: 'Planos', flow: flow.deep_merge('triggers' => plans_keyword)) }
    let(:plans_keyword) { [{ 'type' => 'keyword', 'match' => 'contains', 'keywords' => ['planos'] }] }
    let(:runs) { CrmChatbotRun.where(conversation: conversation).order(:id) }

    def tap_menu(text)
      message(text, content_attributes: { profile_tap: true }).tap { |item| described_class.new(item).perform }
    end

    before { arrive('qual o preço?') }

    it 'starts the chatbot of that option, once' do
      item = tap_menu('Ver planos')
      described_class.new(item).perform

      expect(runs.map { |run| [run.chatbot, run.status] }).to eq([[chatbot, 'cancelled'], [plans, 'waiting']])
    end

    it 'takes the words as the answer when no chatbot has them' do
      tap_menu('Fale conosco')
      expect(runs.pluck(:chatbot_id)).to eq([chatbot.id])
    end

    it 'does not leave the question when the customer types those words' do
      arrive('o azul dos planos')
      expect(runs.pluck(:chatbot_id)).to eq([chatbot.id])
    end
  end

  it 'leaves the rest to the team' do
    arrive('oi')
    expect(CrmChatbotRun.count).to eq(0)
    expect(conversation.reload).to be_open
  end

  it 'leaves the rest to the AI agents of the inbox' do
    add_ai_agent
    item = nil
    expect { item = arrive('oi') }.to have_enqueued_job(Crm::AiAgents::MessageJob)
    expect(Crm::AiAgents::MessageJob).to have_been_enqueued.with(item.id)
    expect(conversation.reload).to be_pending
  end

  it 'does not talk over a person' do
    conversation.update!(assignee: create(:user, account: account))
    arrive('qual o preço?')
    expect(CrmChatbotRun.count).to eq(0)
  end

  it 'gives the conversation back to the AI when the chatbot is turned off' do
    add_ai_agent
    arrive('qual o preço?')
    chatbot.update!(enabled: false)

    expect(CrmChatbotRun.last).to have_attributes(status: 'cancelled', end_reason: 'chatbot_turned_off')
    expect(Crm::Chatbots.in_charge?(conversation.reload)).to be(false)
    expect(conversation).to be_pending
  end

  it 'waits for the customer to write when the WhatsApp window is closed' do
    arrive('qual o preço?')
    run = CrmChatbotRun.last
    closed = instance_double(Conversations::MessageWindowService, can_reply?: false)
    allow(Conversations::MessageWindowService).to receive(:new).and_return(closed)
    run.update!(wake_at: 1.minute.ago, version: create(:crm_chatbot_version, chatbot: chatbot, flow: late_flow))

    Crm::Chatbots::Runner.new(run).wake!

    expect(run.reload).to have_attributes(status: 'waiting', wake_at: nil)
    expect(run.state).to include('block' => 'late', 'phase' => 'held')
    expect(CrmOutboundMessage.count).to eq(1)
  end

  def late_flow
    flow.deep_dup.tap do |late|
      late['blocks'][0]['timeout_next'] = 'late'
      late['blocks'] << { 'id' => 'late', 'type' => 'message', 'text' => 'Ainda está aí?' }
    end
  end
end
