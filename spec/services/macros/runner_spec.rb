require 'rails_helper'

RSpec.describe Macros::Runner do
  let(:account) { create(:account, locale: 'pt_BR') }
  let(:user) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, status: :open, assignee: user) }
  let(:actions) { [action('add_label', 'aguardando'), wait('2', 'hours'), action('resolve_conversation')] }
  let(:macro) { create(:macro, account: account, name: 'Fechar sem resposta', actions: actions) }
  let(:run) { MacroRun.last }

  before do
    freeze_time
    create(:inbox_member, user: user, inbox: inbox)
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming)
  end

  def action(name, *params)
    { 'action_name' => name, 'action_params' => params }
  end

  def wait(amount, unit)
    action('wait_for_silence', amount, unit)
  end

  def start(who = user)
    described_class.start(macro: macro, conversation: conversation, user: who)
  end

  def message(type = :incoming, **)
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: type, **)
  end

  # The same path as in production: events, then the job of every minute.
  def sync
    MacroRunListener.instance.message_created(Events::Base.new('message.created', Time.zone.now, message: conversation.messages.last))
  end

  def pass(time)
    travel(time)
    perform_enqueued_jobs(only: Macros::AdvanceRunJob) { Macros::TickJob.perform_now }
    conversation.reload
  end

  def sent
    conversation.messages.where(message_type: :outgoing, private: false).pluck(:content)
  end

  def notes
    enqueued_jobs.select { |job| job['job_class'] == 'Conversations::ActivityMessageJob' }.map { |job| job['arguments'][1]['content'] }
  end

  describe 'when the contact goes to the blacklist during the wait' do
    let(:actions) { [wait('2', 'hours'), action('send_message', 'Tudo certo?'), action('add_label', 'encerrado')] }

    it 'sends nothing, says so in the conversation and still does the inside steps', :aggregate_failures do
      start
      ContactBlacklist.add!(conversation.contact)
      pass(2.hours)

      expect(run.status).to eq('completed')
      expect(sent).to be_empty
      expect(conversation.label_list).to eq(['encerrado'])
      expect(conversation.messages.activity.pluck(:content)).to include(I18n.t('contact_blacklist.notices.macro', locale: 'pt_BR'))
    end
  end

  describe 'silence' do
    it 'runs the first steps at once, waits, and goes on when the silence is complete' do
      start

      expect(conversation.reload).to have_attributes(status: 'open', label_list: ['aguardando'])
      expect(run).to have_attributes(status: 'waiting', wake_at: 2.hours.from_now, user: user, macro_name: 'Fechar sem resposta')

      pass(119.minutes)
      expect(conversation).to be_open

      pass(1.minute)
      expect(conversation).to be_resolved
      expect(run.reload).to have_attributes(status: 'completed', end_reason: 'finished', ended_at: Time.current)
      expect(notes).to include('A macro "Fechar sem resposta" continuou: o cliente ficou em silêncio por 2 horas')
    end

    it 'runs a macro that begins with the wait' do
      macro.update!(actions: [wait('1', 'days'), action('resolve_conversation')])
      start
      pass(23.hours)
      expect(conversation).to be_open
      pass(1.hour)
      expect(conversation).to be_resolved
    end

    it 'waits as many times as the macro says' do
      macro.update!(actions: [wait('1', 'hours'), action('send_message', 'Ainda está aí?'), wait('30', 'minutes'), action('resolve_conversation')])
      start
      pass(1.hour)
      expect(sent).to eq(['Ainda está aí?'])
      expect(run.reload).to have_attributes(status: 'waiting', wake_at: 30.minutes.from_now)

      pass(30.minutes)
      expect(conversation).to be_resolved
      expect(sent.size).to eq(1)
    end
  end

  describe 'what ends the wait' do
    it 'stops when the customer answers' do
      start
      travel(1.hour)
      message
      sync

      expect(run.reload).to have_attributes(status: 'cancelled', end_reason: 'customer_replied')
      pass(3.hours)
      expect(conversation).to be_open
    end

    it 'stops when the customer answered and the event was lost' do
      start
      travel(1.hour)
      message
      pass(1.hour)

      expect(conversation).to be_open
      expect(run.reload.end_reason).to eq('customer_replied')
    end

    it 'does not mind the messages from before the macro' do
      start
      sync
      expect(run.reload).to be_waiting
    end

    it 'stops when the conversation is resolved by other means' do
      start
      conversation.resolved!
      MacroRunListener.instance.conversation_resolved(Events::Base.new('conversation.resolved', Time.zone.now, conversation: conversation))

      expect(run.reload).to have_attributes(status: 'cancelled', end_reason: 'conversation_resolved')
    end

    it 'waits on a conversation that was already resolved' do
      conversation.resolved!
      macro.update!(actions: [wait('1', 'hours'), action('add_label', 'frio')])
      start
      pass(1.hour)

      expect(conversation.label_list).to eq(['frio'])
    end

    it 'stops when a person cancels, and keeps who did it' do
      start
      described_class.new(run).cancel!(user)

      expect(run.reload).to have_attributes(status: 'cancelled', end_reason: 'cancelled_by_agent', cancelled_by: user)
      pass(3.hours)
      expect(conversation).to be_open
    end
  end

  describe 'messages of the team' do
    it 'counts again from the last message sent to the customer' do
      start
      travel(90.minutes)
      message(:outgoing, sender: user)
      sync
      expect(run.reload.wake_at).to eq(2.hours.from_now)

      pass(30.minutes)
      expect(conversation).to be_open
      pass(90.minutes)
      expect(conversation).to be_resolved
    end

    it 'counts again even when the event was lost' do
      start
      travel(90.minutes)
      message(:outgoing, sender: user)
      pass(30.minutes)

      expect(conversation).to be_open
      expect(run.reload.wake_at).to eq(90.minutes.from_now)
    end

    it 'does not mind private notes' do
      start
      travel(90.minutes)
      message(:outgoing, sender: user, private: true)
      sync
      pass(30.minutes)

      expect(conversation).to be_resolved
    end
  end

  describe 'the same macro twice' do
    it 'keeps the first wait and does not repeat the first steps' do
      macro.update!(actions: [action('send_message', 'Posso ajudar?'), wait('2', 'hours'), action('resolve_conversation')])
      start
      travel(1.hour)

      expect { start }.not_to change(MacroRun, :count)
      expect(sent).to eq(['Posso ajudar?'])
      expect(run.wake_at).to eq(1.hour.from_now)
    end

    it 'can start again after it ended' do
      start
      described_class.new(run).cancel!(user)
      expect { start }.to change(MacroRun, :count).by(1)
    end
  end

  describe 'the macro changes during the wait' do
    it 'goes on with the steps from when it began' do
      start
      macro.update!(actions: [action('add_label', 'outra')])
      pass(2.hours)
      expect(conversation).to be_resolved
    end

    it 'goes on after the macro is removed, with its file' do
      blob = ActiveStorage::Blob.create_and_upload!(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png')
      macro.files.attach(blob)
      macro.update!(actions: [wait('1', 'hours'), action('send_attachment', blob.id)])
      start
      perform_enqueued_jobs { macro.destroy! }
      pass(1.hour)

      file = conversation.messages.outgoing.last.attachments.first.file
      expect(file.blob).to eq(blob)
      perform_enqueued_jobs(only: ActiveStorage::PurgeJob)
      expect(run.reload.files).to be_empty
      expect(file.reload.download).to be_present
    end
  end

  describe 'access of who started it' do
    it 'does nothing and tells it in the conversation when the person lost access' do
      start
      inbox.inbox_members.find_by!(user: user).destroy!
      pass(2.hours)

      expect(conversation).to be_open
      expect(run.reload.end_reason).to eq('access_lost')
      expect(notes).to include('A macro "Fechar sem resposta" parou: quem iniciou não tem mais acesso a esta conversa')
    end

    it 'does nothing when the person was removed' do
      start
      user.destroy!
      pass(2.hours)

      expect(conversation).to be_open
      expect(run.reload).to have_attributes(user_id: nil, end_reason: 'access_lost')
    end
  end

  it 'does not send past the time to reply, tells it, and runs the other steps' do
    macro.update!(actions: [wait('1', 'days'), action('send_message', 'Vamos encerrar.'), action('resolve_conversation')])
    allow_any_instance_of(Conversation).to receive(:can_reply?).and_return(false) # rubocop:disable RSpec/AnyInstance
    start
    pass(1.day)

    expect(sent).to be_empty
    expect(conversation).to be_resolved
    expect(notes).to include('A macro "Fechar sem resposta" não enviou a mensagem: o prazo para responder ao cliente acabou')
  end

  describe 'an answer while the last steps run' do
    it 'does not run the steps left' do
      macro.update!(actions: [wait('1', 'hours'), action('add_label', 'frio'), action('send_message', 'Vamos encerrar.')])
      start
      allow_any_instance_of(Macros::ExecutionService).to receive(:add_label) { message } # rubocop:disable RSpec/AnyInstance
      pass(1.hour)

      expect(sent).to be_empty
      expect(run.reload.end_reason).to eq('customer_replied')
    end

    it 'opens again the conversation that this macro resolved' do
      start
      allow_any_instance_of(Macros::ExecutionService).to receive(:resolve_conversation) do # rubocop:disable RSpec/AnyInstance
        message
        Conversation.find(conversation.id).resolved!
      end
      pass(2.hours)

      expect(conversation).to be_open
    end
  end

  describe 'a worker that died' do
    before { macro.update!(actions: [wait('1', 'hours'), action('send_message', 'Vamos encerrar.'), action('resolve_conversation')]) }

    it 'goes on from where it stopped, without sending twice' do
      start
      # Cut between the message and the last step: like a SIGKILL, this is not an error to rescue.
      cut = true
      allow_any_instance_of(Macros::ExecutionService).to receive(:resolve_conversation) do # rubocop:disable RSpec/AnyInstance
        cut ? raise(NoMemoryError) : Conversation.find(conversation.id).resolved!
      end
      travel(1.hour)
      expect { described_class.new(run).advance! }.to raise_error(NoMemoryError)
      expect(run.reload).to have_attributes(status: 'running', cursor: 2)

      cut = false
      pass(5.minutes)
      expect(conversation).to be_open
      pass(6.minutes)

      expect(conversation).to be_resolved
      expect(sent).to eq(['Vamos encerrar.'])
    end

    it 'is moved only once when two workers take it' do
      start
      travel(1.hour)
      first = described_class.new(MacroRun.find(run.id))
      second = described_class.new(MacroRun.find(run.id))
      first.advance!
      second.advance!

      expect(sent).to eq(['Vamos encerrar.'])
    end
  end

  # A macro is not a follow-up: it does not need the module and is not listed as one.
  it 'works with the follow-ups turned off, and creates none' do
    account.disable_features!('crm_followups')
    expect { start }.not_to change(CrmFollowupRun, :count)
    pass(2.hours)

    expect(conversation).to be_resolved
  end

  it 'stops the follow-ups of the conversation when it resolves it, and only them' do
    flow = create(:crm_followup_flow, :active, account: account)
    waiting = { flow: flow, status: :waiting, wake_at: 1.day.from_now }
    followup = create(:crm_followup_run, conversation: conversation, **waiting)
    other = create(:crm_followup_run, conversation: create(:conversation, account: account, inbox: inbox), **waiting)
    start
    pass(119.minutes)
    expect(followup.reload).to be_waiting

    # The same path as in production: the event of the resolved conversation.
    pass(1.minute)
    perform_enqueued_jobs(only: EventDispatcherJob)

    expect(conversation).to be_resolved
    expect(followup.reload).to have_attributes(status: 'cancelled', end_reason: 'conversation_resolved')
    expect(other.reload).to be_waiting
    expect(run.reload).to have_attributes(status: 'completed', end_reason: 'finished')
  end

  it 'does not stop at a step that fails' do
    macro.update!(actions: [wait('1', 'hours'), action('add_label', 'frio'), action('resolve_conversation')])
    start
    allow_any_instance_of(Macros::ExecutionService).to receive(:add_label).and_raise(StandardError) # rubocop:disable RSpec/AnyInstance
    pass(1.hour)

    expect(conversation).to be_resolved
  end

  it 'leaves nobody signed in after it runs' do
    start
    expect(Current.user).to be_nil
  end

  describe 'in a conversation the AI takes care of' do
    let(:conversation) { create(:conversation, account: account, inbox: inbox, status: :open) }
    let(:actions) { [action('send_message', 'Estamos encerrando'), wait('1', 'hours'), action('resolve_conversation')] }
    let!(:agent) { create(:crm_ai_agent, account: account).tap { |item| item.crm_ai_agent_inboxes.create!(inbox: inbox) } }

    # With "Só o atribuído responde" on, only the AI answers a conversation
    # nobody took: the macro of a person sends nothing and says so.
    it 'sends nothing for a person who did not take the conversation' do
      start

      expect(conversation.messages.outgoing).to be_empty
      expect(conversation.messages.activity.last.content).to include('Fechar sem resposta', user.name)
    end

    context 'with "Só o atribuído responde" off' do
      before { account.update!(reply_only_assignee: false) }

      def tab(name)
        Crm::Attendance.new(account: account, user: user, administrator: false).conversations(name).pluck(:id)
      end

      it 'leaves the AI in charge while it waits, and the conversation out of the queue, until it resolves it' do
        start

        expect(conversation.messages.outgoing.last.content_attributes).to include('macro_run_id' => run.id)
        expect(CrmAiHandoff.where(conversation: conversation)).to be_empty

        pass(1.hour)
        expect(conversation).to be_resolved
        expect(tab('queue') + tab('mine') + tab('automatic')).to be_empty
      end

      it 'stops when the customer answers, and the AI is the one to answer' do
        start
        travel(10.minutes)
        expect { message }.to have_enqueued_job(Crm::AiAgents::MessageJob)
        sync

        expect(run.reload).to have_attributes(status: 'cancelled', end_reason: 'customer_replied')
        expect(CrmAiHandoff.paused_for?(conversation)).to be(false)
        pass(2.hours)
        expect(conversation).to be_open
      end

      it 'gives back what a person had when it resolves the conversation, out of the queue and of Minhas' do
        create(:crm_ai_handoff, account: account, conversation: conversation, crm_ai_agent: agent, reason: 'customer_asked')
        start
        expect(tab('queue')).to be_empty
        expect(tab('mine')).to eq([conversation.id])

        pass(1.hour)
        expect(conversation).to be_resolved
        expect(CrmAiHandoff.last.status).to eq('released')
        expect(tab('queue') + tab('mine')).to be_empty
      end

      it 'takes over like any reply when the macro does not wait' do
        macro.update!(actions: [action('send_message', 'Oi, sou a Ana')])
        Macros::ExecutionService.new(macro, conversation, user).perform

        expect(CrmAiHandoff.find_by!(conversation: conversation)).to have_attributes(reason: 'manual', status: 'acknowledged')
      end
    end
  end
end
