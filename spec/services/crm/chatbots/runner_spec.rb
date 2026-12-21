require 'rails_helper'

# One conversation from the customer's message to the end, with the real
# listener, jobs and queue.
RSpec.describe Crm::Chatbots::Runner do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:channel) { create(:channel_widget, account: account) }
  let(:inbox) { channel.inbox }
  let(:contact) { create(:contact, account: account, name: 'Ana Souza') }
  let(:human) { create(:user, account: account, role: :agent) }
  let(:team) { create(:team, account: account) }
  let(:blocks) do
    [block('hi', 'message', text: 'Oi {{contact.first_name}}!', next: 'menu'),
     block('menu', 'menu', text: 'Escolha', options: [{ 'title' => 'E-mail', 'next' => 'mail' }, { 'title' => 'Pessoa', 'next' => 'team' },
                                                      { 'title' => 'Esperar', 'next' => 'wait' }, { 'title' => 'Outro' }]),
     block('mail', 'question', text: 'Qual?', answer_type: 'email', save_to: 'contact.email', next: 'bye'),
     block('bye', 'end', text: 'Anotado!'), block('team', 'team', text: 'Já chamo.', team_id: team.id, user_id: human.id),
     block('wait', 'wait', amount: 1, unit: 'minutes', next: 'bye')]
  end
  let!(:chatbot) { create(:crm_chatbot, account: account, inbox: inbox, flow: flow) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact) }
  let(:run) { CrmChatbotRun.find_by!(conversation: conversation) }

  before { create(:inbox_member, inbox: inbox, user: human) }

  def flow
    { 'triggers' => [{ 'type' => 'any_message' }], 'start' => blocks.first['id'], 'blocks' => blocks }
  end

  def block(id, type, **details)
    { 'id' => id, 'type' => type }.merge(details.stringify_keys)
  end

  # The jobs that are due now; later ones stay in the queue.
  def work
    ours = ->(job) { job['job_class'].to_s.start_with?('Crm::') }
    perform_enqueued_jobs(only: ours, at: Time.current) while enqueued_jobs.any? { |job| ours.call(job) && due?(job) }
  end

  def due?(job)
    job[:at].nil? || job[:at] <= Time.current.to_f
  end

  def customer(text, conversation: self.conversation)
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, sender: conversation.contact, content: text)
    travel 5.seconds
    work
  end

  def said
    conversation.messages.reload.outgoing.where(private: false).order(:id).pluck(:content)
  end

  around { |example| travel_to(Time.zone.local(2026, 12, 19, 10)) { example.run } }

  it 'starts the conversation pending, answers and ends it after the last words', :aggregate_failures do
    expect(conversation).to be_pending
    customer('oi')
    expect(said).to eq(['Oi Ana!', 'Escolha'])
    menu = conversation.messages.outgoing.order(:id).last
    expect(menu).to have_attributes(content_type: 'input_select', sender: nil)
    expect(menu.items.pluck('title')).to eq(%w[E-mail Pessoa Esperar Outro])
    expect(run).to have_attributes(status: 'waiting', version: chatbot.published_version)

    customer('1')
    customer('ana@exemplo.com')
    travel 10.seconds
    work

    expect(said).to eq(['Oi Ana!', 'Escolha', 'Qual?', 'Anotado!'])
    expect(contact.reload.email).to eq('ana@exemplo.com')
    expect(run.reload).to have_attributes(status: 'completed', end_reason: 'flow_finished', wake_at: nil)
    expect(conversation.reload).to be_resolved
  end

  it 'never says the same thing twice when a job runs again' do
    customer('oi')
    message = conversation.messages.incoming.order(:id).last
    3.times { Crm::Chatbots::MessageJob.perform_now(message.id) }
    Crm::Chatbots::WakeJob.perform_now(run.id)
    work
    expect(said).to eq(['Oi Ana!', 'Escolha'])
    expect(CrmChatbotRun.count).to eq(1)
  end

  it 'reads a burst of messages once' do
    ['oi', 'tudo bem?', 'queria uma coisa'].each do |text|
      create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, sender: contact, content: text)
    end
    travel 5.seconds
    work
    expect(said).to eq(['Oi Ana!', 'Escolha'])
    expect(run.last_message_id).to eq(conversation.messages.incoming.order(:id).last.id)
  end

  it 'passes the conversation to the team and the person of the block' do
    customer('oi')
    customer('pessoa')

    expect(said.last).to eq('Já chamo.')
    expect(run.reload).to have_attributes(status: 'to_human', end_reason: 'team')
    expect(conversation.reload).to have_attributes(status: 'open', team: team, assignee: human)
    expect(CrmAiHandoff.find_by!(conversation: conversation)).to have_attributes(reason: 'chatbot', summary: chatbot.name, crm_ai_agent: nil)
  end

  it 'passes the conversation to the team when the flow ends and no AI agent answers here' do
    customer('oi')
    customer('outro')
    expect(run.reload).to have_attributes(status: 'to_human', end_reason: 'flow_ended')
    expect(conversation.reload).to be_open
  end

  it 'passes the conversation to the AI agents, which then answer until it is resolved' do
    create(:crm_ai_agent, account: account).crm_ai_agent_inboxes.create!(inbox: inbox)
    allow(Crm::AiAgents::MessageJob).to receive(:perform_later)
    customer('oi')
    expect(Crm::AiAgents::MessageJob).not_to have_received(:perform_later)
    customer('outro')

    expect(Crm::AiAgents::MessageJob).to have_received(:perform_later).with(conversation.messages.incoming.order(:id).last.id).once
    expect(run.reload).to have_attributes(status: 'to_ai', ai_in_charge: true)
    expect(conversation.reload).to be_pending
    expect(Crm::Chatbots.in_charge?(conversation)).to be(false)

    conversation.resolved!
    expect(run.reload.ai_in_charge).to be(false)
  end

  it 'passes to the team, not to the AI agents, a contact with the AI blocked' do
    create(:crm_ai_agent, account: account).crm_ai_agent_inboxes.create!(inbox: inbox)
    CrmContactAiBlock.block!(contact)
    allow(Crm::AiAgents::MessageJob).to receive(:perform_later)
    customer('oi')
    customer('outro')

    expect(Crm::AiAgents::MessageJob).not_to have_received(:perform_later)
    expect(run.reload).to have_attributes(status: 'to_human', end_reason: 'flow_ended')
    expect(conversation.reload).to be_open
    expect(CrmAiHandoff.where(conversation: conversation).pluck(:reason, :crm_ai_agent_id)).to eq([['chatbot', nil]])
  end

  it 'goes on after a pause, even without its own job' do
    customer('oi')
    customer('esperar')
    expect(run.wake_at).to be_within(10.seconds).of(1.minute.from_now)
    clear_enqueued_jobs

    travel 2.minutes
    Crm::Chatbots::TickJob.perform_now
    work
    expect(said.last).to eq('Anotado!')
    expect(run.reload.state['phase']).to eq('closing').or be_nil
  end

  it 'ends in silence when the customer does not answer the menu' do
    customer('oi')
    travel 24.hours
    Crm::Chatbots::TickJob.perform_now
    work

    expect(said.size).to eq(2)
    expect(run.reload).to have_attributes(status: 'completed', end_reason: 'no_reply')
    expect(conversation.reload).to be_pending
  end

  describe 'when a person takes over' do
    before do
      create(:crm_send_guard, inbox: inbox, min_interval_seconds: 60)
      customer('oi')
    end

    def expect_silence
      expect(run.reload).to have_attributes(status: 'cancelled', end_reason: 'human_took_over')
      expect(CrmOutboundMessage.where(content: 'Escolha').pluck(:status)).to eq(['cancelled'])
      travel 2.minutes
      customer('1')
      expect(said.grep('Escolha')).to be_empty
    end

    it 'stops when somebody is assigned' do
      conversation.update!(assignee: human)
      expect_silence
    end

    it 'stops when somebody opens the conversation' do
      conversation.open!
      expect_silence
    end

    it 'stops when somebody writes to the customer' do
      create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing, sender: human, content: 'Oi')
      expect_silence
    end
  end

  it 'passes the conversation to the team when the flow breaks' do
    customer('oi')
    allow(Crm::Chatbots::Choices).to receive(:pick).and_raise(StandardError, 'boom')
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, sender: contact, content: '1')
    4.times do
      travel 1.minute
      work
    end

    expect(run.reload).to have_attributes(status: 'failed', end_reason: 'error')
    expect(conversation.reload).to be_open
    expect(said).to eq(['Oi Ana!', 'Escolha'])
  end

  it 'keeps nothing of a pass that breaks in the middle' do
    allow(Crm::Outbound).to receive(:enqueue).and_wrap_original do |enqueue, **options|
      raise 'boom' if options[:content] == 'Escolha'

      enqueue.call(**options)
    end
    message = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, sender: contact, content: 'oi')

    expect { described_class.start(chatbot: chatbot, conversation: conversation, message: message) }.to raise_error('boom')
    expect(CrmChatbotRun.count).to eq(0)
    expect(CrmOutboundMessage.count).to eq(0)
  end

  it 'takes the option picked on the website chat' do
    customer('oi')
    menu = conversation.messages.outgoing.order(:id).last
    menu.update!(submitted_values: [{ title: 'E-mail', value: 'E-mail' }])
    2.times do
      travel 5.seconds
      work
    end
    expect(said.last).to eq('Qual?')

    Crm::Chatbots::ChoiceJob.perform_now(run.id, menu.content_attributes['crm_outbound_id'], 'Pessoa')
    work
    expect(said.last).to eq('Qual?')
  end

  describe 'actions' do
    let(:sales) { create(:team, account: account) }
    let(:followup) { create(:crm_followup_flow, :active, account: account) }
    let(:blocks) do
      [block('act', 'action', next: 'bye', actions: [{ 'type' => 'set_team', 'team_id' => sales.id },
                                                     { 'type' => 'start_followup', 'followup_id' => followup.id }]),
       block('bye', 'message', text: 'Pronto!', next: 'menu'),
       block('menu', 'menu', text: 'Mais algo?', options: [{ 'title' => 'Não' }])]
    end

    it 'changes the team and starts the follow-up, and the chatbot goes on', :aggregate_failures do
      customer('oi')

      expect(conversation.reload.team).to eq(sales)
      expect(conversation.assignee).to be_nil
      expect(CrmFollowupRun.find_by!(conversation: conversation, flow: followup).start_reason).to eq('chatbot')
      expect(run.reload).to be_active
      expect(said).to eq(['Pronto!', 'Mais algo?'])
    end

    it 'goes on when the follow-up is off' do
      followup.update!(active: false)
      customer('oi')

      expect(CrmFollowupRun.where(conversation: conversation)).to be_empty
      expect(said).to eq(['Pronto!', 'Mais algo?'])
    end
  end

  it 'leaves everything to the team when the account loses the module' do
    customer('oi')
    account.disable_features!('chatbots')
    customer('1')

    expect(run.reload).to have_attributes(status: 'cancelled')
    expect(said.size).to eq(2)
    expect(conversation.reload).to be_open
  end

  it 'finishes the version it started with' do
    customer('oi')
    changed = flow.deep_dup
    changed['blocks'][2]['text'] = 'Novo texto'
    versions = Crm::Chatbots::Versions.new(chatbot.reload)
    versions.save_draft!(changed)
    versions.publish!

    customer('1')
    expect(said.last).to eq('Qual?')
  end
end
