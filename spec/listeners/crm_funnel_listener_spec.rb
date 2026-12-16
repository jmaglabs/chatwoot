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
end
