require 'rails_helper'

describe CrmFunnelListener do
  let(:listener) { described_class.instance }
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:funnel) { create(:crm_funnel, :with_stages, account: account) }
  let(:first_stage) { funnel.stages.first }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }

  def event(name, data)
    Events::Base.new(name, Time.zone.now, data)
  end

  def conversation_created
    listener.conversation_created(event('conversation.created', conversation: conversation))
  end

  describe 'auto_create_tasks' do
    before { create(:crm_funnel_inbox, funnel: funnel, inbox: inbox) }

    it 'does nothing while switched off' do
      expect { conversation_created }.not_to change(CrmTask, :count)
    end

    it 'creates a card in the first open stage for conversations of linked inboxes' do
      funnel.update!(auto_create_tasks: true)
      conversation.contact.update!(name: 'Ana Ribeiro')

      conversation_created

      expect(CrmTask.last).to have_attributes(funnel_id: funnel.id, stage_id: first_stage.id, conversation_id: conversation.id,
                                              title: 'Ana Ribeiro', assignee_id: nil, position: 0)
    end

    it 'ignores conversations of other inboxes and existing cards' do
      funnel.update!(auto_create_tasks: true)
      other_conversation = create(:conversation, account: account)

      listener.conversation_created(event('conversation.created', conversation: other_conversation))
      conversation_created
      conversation_created

      expect(CrmTask.pluck(:conversation_id)).to eq([conversation.id])
    end

    it 'records the funnel as the author of the change' do
      funnel.update!(auto_create_tasks: true)
      allow(Rails.configuration.dispatcher).to receive(:dispatch)

      conversation_created

      expect(Rails.configuration.dispatcher).to have_received(:dispatch)
        .with(Events::Types::CRM_TASK_CREATED, anything, hash_including(performed_by: funnel))
      expect(Current.executed_by).to be_nil
    end
  end

  describe 'auto_assign_task' do
    let(:agents) { create_list(:user, 2, account: account).sort_by(&:id) }

    before do
      funnel.update!(auto_create_tasks: true)
      create(:crm_funnel_inbox, funnel: funnel, inbox: inbox)
      agents.each { |agent| create(:crm_funnel_member, funnel: funnel, user: agent) }
    end

    it 'leaves new cards without owner while switched off' do
      conversation_created

      expect(CrmTask.last.assignee).to be_nil
    end

    it 'gives new cards to the members in turns' do
      funnel.update!(auto_assign_task: true)

      conversations = create_list(:conversation, 3, account: account, inbox: inbox)
      conversations.each { |item| listener.conversation_created(event('conversation.created', conversation: item)) }

      owners = conversations.map { |item| CrmTask.find_by(conversation: item).assignee }
      expect(owners).to eq([agents[0], agents[1], agents[0]])
      expect(funnel.reload.last_assigned_user).to eq(agents[0])
    end
  end

  describe 'auto_assign_conversation' do
    let(:agent) { create(:user, account: account) }
    let(:task) { create(:crm_task, funnel: funnel, stage: first_stage, conversation: conversation, assignee: agent) }

    before do
      create(:crm_funnel_member, funnel: funnel, user: agent)
      create(:inbox_member, inbox: inbox, user: agent)
    end

    def assignee_changed
      listener.crm_task_updated(event('crm.task_updated', task: task, changed_attributes: %w[assignee_id updated_at]))
    end

    it 'does nothing while switched off' do
      assignee_changed

      expect(conversation.reload.assignee).to be_nil
    end

    it 'assigns the conversation to the card owner' do
      funnel.update!(auto_assign_conversation: true)

      assignee_changed

      expect(conversation.reload.assignee).to eq(agent)
    end

    it 'also runs for new cards that already have an owner' do
      funnel.update!(auto_assign_conversation: true)

      listener.crm_task_created(event('crm.task_created', task: task))

      expect(conversation.reload.assignee).to eq(agent)
    end

    it 'keeps the current conversation assignee' do
      funnel.update!(auto_assign_conversation: true)
      current = create(:user, account: account)
      create(:inbox_member, inbox: inbox, user: current)
      conversation.update!(assignee: current)

      assignee_changed

      expect(conversation.reload.assignee).to eq(current)
    end

    it 'skips owners who are not in the conversation inbox' do
      funnel.update!(auto_assign_conversation: true)
      InboxMember.where(inbox: inbox, user: agent).delete_all

      assignee_changed

      expect(conversation.reload.assignee).to be_nil
    end

    it 'ignores updates that do not change the owner' do
      funnel.update!(auto_assign_conversation: true)

      listener.crm_task_updated(event('crm.task_updated', task: task, changed_attributes: %w[title]))

      expect(conversation.reload.assignee).to be_nil
    end
  end

  describe 'resolve_conversation_on_task_done' do
    let(:task) { create(:crm_task, funnel: funnel, stage: first_stage, conversation: conversation) }

    def stage_changed(stage, performed_by: nil)
      task.update!(stage: stage)
      listener.crm_task_stage_changed(event('crm.task_stage_changed', task: task, performed_by: performed_by))
    end

    it 'does nothing while switched off' do
      stage_changed(funnel.won_stage)

      expect(conversation.reload).to be_open
    end

    it 'resolves the conversation when the card is won or lost' do
      funnel.update!(resolve_conversation_on_task_done: true)

      stage_changed(funnel.lost_stage)

      expect(conversation.reload).to be_resolved
    end

    it 'ignores moves between open stages' do
      funnel.update!(resolve_conversation_on_task_done: true)

      stage_changed(funnel.stages.second)

      expect(conversation.reload).to be_open
    end

    it 'leaves the conversation open when an AI agent closed the card' do
      funnel.update!(resolve_conversation_on_task_done: true)
      ai_agent = create(:crm_ai_agent, account: account)

      stage_changed(funnel.won_stage, performed_by: ai_agent.agent_bot)

      expect(conversation.reload).to be_open
    end

    it 'still resolves for other bots' do
      funnel.update!(resolve_conversation_on_task_done: true)

      stage_changed(funnel.won_stage, performed_by: create(:agent_bot, account: account))

      expect(conversation.reload).to be_resolved
    end
  end

  describe 'win_task_on_conversation_resolved' do
    let!(:task) { create(:crm_task, funnel: funnel, stage: first_stage, conversation: conversation) }

    def conversation_resolved(performed_by: nil)
      listener.conversation_resolved(event('conversation.resolved', conversation: conversation, performed_by: performed_by))
    end

    it 'does nothing while switched off' do
      conversation_resolved

      expect(task.reload.stage).to eq(first_stage)
    end

    it 'moves the open cards of the conversation to the won stage' do
      funnel.update!(win_task_on_conversation_resolved: true)

      conversation_resolved

      expect(task.reload).to have_attributes(stage_id: funnel.won_stage.id, closed_at: be_present)
    end

    it 'leaves lost cards and funnels without a won stage alone' do
      funnel.update!(win_task_on_conversation_resolved: true)
      task.update!(stage: funnel.lost_stage)
      no_won = create(:crm_funnel, account: account, win_task_on_conversation_resolved: true)
      other_task = create(:crm_task, funnel: no_won, stage: create(:crm_funnel_stage, funnel: no_won), conversation: conversation)

      conversation_resolved

      expect(task.reload.stage).to eq(funnel.lost_stage)
      expect(other_task.reload.stage.funnel).to eq(no_won)
      expect(other_task.stage).to be_open
    end
  end

  describe 'loop guard' do
    let(:task) { create(:crm_task, funnel: funnel, stage: first_stage, conversation: conversation) }

    it 'ignores conversations resolved by a funnel automation' do
      funnel.update!(win_task_on_conversation_resolved: true)
      task

      listener.conversation_resolved(event('conversation.resolved', conversation: conversation, performed_by: funnel))

      expect(task.reload.stage).to eq(first_stage)
    end

    it 'ignores cards closed by a funnel automation' do
      funnel.update!(resolve_conversation_on_task_done: true)
      task.update!(stage: funnel.won_stage)

      listener.crm_task_stage_changed(event('crm.task_stage_changed', task: task, performed_by: funnel))

      expect(conversation.reload).to be_open
    end

    context 'with every automation switched on' do
      let(:agent) { create(:user, account: account) }

      before do
        funnel.update!(CrmFunnel::AUTOMATION_FLAGS.index_with(true))
        create(:crm_funnel_inbox, funnel: funnel, inbox: inbox)
        create(:crm_funnel_member, funnel: funnel, user: agent)
        create(:inbox_member, inbox: inbox, user: agent)
      end

      it 'creates and assigns the card, then settles after the card is won' do
        perform_enqueued_jobs(only: EventDispatcherJob) { conversation }
        task = CrmTask.find_by!(conversation: conversation)
        expect(task.assignee).to eq(agent)
        expect(conversation.reload.assignee).to eq(agent)

        perform_enqueued_jobs(only: EventDispatcherJob) { task.place!(funnel.won_stage, 0) }

        expect(conversation.reload).to be_resolved
        expect(task.reload.stage).to eq(funnel.won_stage)
        expect(task.stage_changes.count).to eq(2)
      end

      it 'wins the card once when an agent resolves the conversation' do
        perform_enqueued_jobs(only: EventDispatcherJob) { conversation }
        task = CrmTask.find_by!(conversation: conversation)

        perform_enqueued_jobs(only: EventDispatcherJob) { conversation.update!(status: :resolved) }

        expect(task.reload.stage).to eq(funnel.won_stage)
        expect(task.stage_changes.count).to eq(2)
        expect(conversation.reload).to be_resolved
      end
    end
  end

  describe 'event routes' do
    let(:open_stage) { funnel.stages.second }
    let!(:task) { create(:crm_task, funnel: funnel, stage: first_stage, conversation: conversation) }

    def route_to(event, stage = open_stage)
      funnel.update!(event_routes: { event => stage.id })
    end

    describe 'customer_replied' do
      before { route_to('customer_replied') }

      it 'moves the card when the customer sends a message' do
        message = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming)

        listener.message_created(event('message.created', message: message))

        expect(task.reload.stage).to eq(open_stage)
      end

      it 'ignores agent replies, private notes and activity messages' do
        [
          { message_type: :outgoing },
          { message_type: :incoming, private: true },
          { message_type: :activity }
        ].each do |attributes|
          message = create(:message, account: account, inbox: inbox, conversation: conversation, **attributes)
          listener.message_created(event('message.created', message: message))
        end

        expect(task.reload.stage).to eq(first_stage)
      end

      it 'runs from the real message event' do
        perform_enqueued_jobs(only: EventDispatcherJob) do
          create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming)
        end

        expect(task.reload.stage).to eq(open_stage)
      end
    end

    describe 'conversation_resolved' do
      it 'moves the card when the conversation is resolved' do
        route_to('conversation_resolved')

        perform_enqueued_jobs(only: EventDispatcherJob) { conversation.update!(status: :resolved) }

        expect(task.reload.stage).to eq(open_stage)
      end

      it 'lets the "win the card" automation run first and leaves the won card alone' do
        route_to('conversation_resolved')
        funnel.update!(win_task_on_conversation_resolved: true)

        listener.conversation_resolved(event('conversation.resolved', conversation: conversation))

        expect(task.reload.stage).to eq(funnel.won_stage)
      end
    end

    describe 'a reply that reopens a conversation' do
      def capture_reopening
        conversation.update!(status: :resolved)
        captured = []
        allow(Rails.configuration.dispatcher).to receive(:dispatch).and_wrap_original do |original, name, time, data|
          captured << event(name, data) if [Events::Types::MESSAGE_CREATED, Events::Types::CONVERSATION_UPDATED].include?(name)
          original.call(name, time, data)
        end
        create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming)
        expect(captured.map(&:method_name).map(&:to_s)).to include('message_created', 'conversation_updated')
        captured
      end

      def replay_reopening(reverse)
        captured = capture_reopening
        captured.reverse! if reverse
        captured.each { |item| listener.public_send(item.method_name, item) }
      end

      %i[won_stage lost_stage].product([true, false]).each do |closing_stage, reverse|
        it "prioritizes reopening for #{closing_stage}, reversed: #{reverse}" do
          task.place!(funnel.public_send(closing_stage))
          funnel.update!(event_routes: { 'conversation_reopened' => open_stage.id, 'customer_replied' => first_stage.id })
          expect { replay_reopening(reverse) }.to change(task.stage_changes, :count).by(1)
          expect(task.reload.stage).to eq(open_stage)
          reply = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming)
          listener.message_created(event('message.created', message: reply))
          expect(task.reload.stage).to eq(first_stage)
        end

        it "keeps #{closing_stage} without a reopening route, reversed: #{reverse}" do
          task.place!(funnel.public_send(closing_stage))
          route_to('customer_replied')
          expect { replay_reopening(reverse) }.not_to change(task.stage_changes, :count)
          expect(task.reload.stage).to eq(funnel.public_send(closing_stage))
        end
      end

      [true, false].each do |reverse|
        it "moves an open card by the reply route without a reopening route, reversed: #{reverse}" do
          route_to('customer_replied')
          expect { replay_reopening(reverse) }.to change(task.stage_changes, :count).by(1)
          expect(task.reload.stage).to eq(open_stage)
        end

        it "lets the reopening route own an open card, reversed: #{reverse}" do
          third_stage = create(:crm_funnel_stage, funnel: funnel, name: 'Retorno', position: 4)
          funnel.update!(event_routes: { 'conversation_reopened' => third_stage.id, 'customer_replied' => open_stage.id })
          replay_reopening(reverse)
          expect(task.reload.stage).to eq(third_stage)
        end
      end
    end

    describe 'conversation_reopened' do
      before do
        route_to('conversation_reopened')
        task.place!(funnel.won_stage, 0)
      end

      it 'brings a closed card back when a resolved conversation opens again' do
        conversation.update!(status: :resolved)

        perform_enqueued_jobs(only: EventDispatcherJob) { conversation.update!(status: :open) }

        expect(task.reload).to have_attributes(stage_id: open_stage.id, closed_at: nil)
      end

      it 'also counts resolved -> pending' do
        listener.conversation_updated(event('conversation.updated', conversation: conversation,
                                                                    changed_attributes: { 'status' => %w[resolved pending] }))

        expect(task.reload.stage).to eq(open_stage)
      end

      it 'ignores other status changes and other updates' do
        [{ 'status' => %w[pending open] }, { 'status' => %w[open resolved] }, { 'assignee_id' => [nil, 1] }, nil, %w[status]]
          .each do |changes|
          listener.conversation_updated(event('conversation.updated', conversation: conversation, changed_attributes: changes))
        end

        expect(task.reload.stage).to eq(funnel.won_stage)
      end
    end

    describe 'case_opened' do
      before { route_to('case_opened') }

      it 'moves the card when a support case is opened in the conversation' do
        perform_enqueued_jobs(only: EventDispatcherJob) do
          SupportCase.create!(conversation: conversation, title: 'Pedido atrasado', details: 'Cliente sem resposta da entrega')
        end

        expect(task.reload.stage).to eq(open_stage)
      end

      it 'dispatches support_case.created after the case is saved' do
        allow(Rails.configuration.dispatcher).to receive(:dispatch)

        support_case = SupportCase.create!(conversation: conversation, title: 'Troca', details: 'Produto com defeito')

        expect(Rails.configuration.dispatcher).to have_received(:dispatch)
          .with(Events::Types::SUPPORT_CASE_CREATED, anything,
                hash_including(support_case: support_case, conversation: conversation, account: account))
      end
    end

    it 'does nothing without a route' do
      message = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming)

      listener.message_created(event('message.created', message: message))
      listener.conversation_resolved(event('conversation.resolved', conversation: conversation))

      expect(task.reload.stage).to eq(first_stage)
    end
  end
end
