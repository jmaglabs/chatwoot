require 'rails_helper'

RSpec.describe CrmTask do
  let(:account) { create(:account) }
  let(:funnel) { create(:crm_funnel, :with_stages, account: account) }
  let(:first_stage) { funnel.stages.first }
  let(:second_stage) { funnel.stages.second }
  let(:won_stage) { funnel.won_stage }
  let(:lost_stage) { funnel.lost_stage }

  describe 'validations' do
    it 'requires a title' do
      task = build(:crm_task, funnel: funnel, stage: first_stage, title: '')

      expect(task).not_to be_valid
      expect(task.errors[:title]).to include(I18n.t('crm_funnels.errors.title_blank'))
    end

    it 'rejects a stage from another funnel' do
      other_stage = create(:crm_funnel_stage, funnel: create(:crm_funnel, account: account))
      task = build(:crm_task, funnel: funnel, stage: other_stage)

      expect(task).not_to be_valid
      expect(task.errors[:stage]).to include(I18n.t('crm_funnels.errors.stage_not_in_funnel'))
    end

    it 'rejects an unknown priority' do
      expect(build(:crm_task, funnel: funnel, stage: first_stage, priority: 'later')).not_to be_valid
      expect(build(:crm_task, funnel: funnel, stage: first_stage, priority: nil)).to be_valid
    end

    it 'allows one card per conversation in each funnel' do
      conversation = create(:conversation, account: account)
      create(:crm_task, funnel: funnel, stage: first_stage, conversation: conversation)

      duplicate = build(:crm_task, funnel: funnel, stage: first_stage, conversation: conversation)
      expect(duplicate).not_to be_valid
      expect(duplicate.errors[:conversation_id]).to include(I18n.t('crm_funnels.errors.conversation_taken'))

      other_funnel = create(:crm_funnel, :with_stages, account: account)
      expect(build(:crm_task, funnel: other_funnel, stage: other_funnel.stages.first, conversation: conversation)).to be_valid
    end

    it 'rejects a conversation from another account' do
      task = build(:crm_task, funnel: funnel, stage: first_stage, conversation: create(:conversation))

      expect(task).not_to be_valid
      expect(task.errors[:conversation]).to be_present
    end

    it 'only accepts admins and members as assignee when the funnel has members' do
      member = create(:user, account: account)
      create(:crm_funnel_member, funnel: funnel, user: member)
      outsider = create(:user, account: account)
      admin = create(:user, account: account, role: :administrator)

      expect(build(:crm_task, funnel: funnel, stage: first_stage, assignee: member)).to be_valid
      expect(build(:crm_task, funnel: funnel, stage: first_stage, assignee: admin)).to be_valid
      task = build(:crm_task, funnel: funnel, stage: first_stage, assignee: outsider)
      expect(task).not_to be_valid
      expect(task.errors[:assignee]).to include(I18n.t('crm_funnels.errors.assignee_not_allowed'))
      expect(build(:crm_task, funnel: funnel, stage: first_stage, assignee_id: 0)).not_to be_valid
    end
  end

  describe 'linked conversation' do
    it 'takes the contact from the conversation' do
      conversation = create(:conversation, account: account)
      task = create(:crm_task, funnel: funnel, stage: first_stage, conversation: conversation)

      expect(task.contact).to eq(conversation.contact)
    end
  end

  describe 'stage tracking' do
    it 'records the first stage and every stage change with the user who made it' do
      user = create(:user, account: account)
      task = create(:crm_task, funnel: funnel, stage: first_stage)
      Current.user = user
      task.update!(stage: second_stage)

      changes = task.stage_changes.reload
      expect(changes.map { |change| [change.from_stage_id, change.to_stage_id] }).to eq([[nil, first_stage.id], [first_stage.id, second_stage.id]])
      expect(changes.last.user).to eq(user)
    ensure
      Current.reset
    end

    it 'resets the time in stage and sets closed_at on won or lost stages' do
      task = travel_to(2.days.ago) { create(:crm_task, funnel: funnel, stage: first_stage) }

      freeze_time do
        task.update!(stage: won_stage)
        expect(task.stage_entered_at).to eq(Time.current)
        expect(task.closed_at).to eq(Time.current)
      end

      task.update!(stage: second_stage)
      expect(task.closed_at).to be_nil

      task.update!(stage: lost_stage)
      expect(task.closed_at).to be_present
    end
  end

  describe '#place!' do
    def positions(stage)
      described_class.where(stage: stage).ordered.pluck(:title, :position)
    end

    let!(:task_a) { create(:crm_task, funnel: funnel, stage: first_stage, title: 'A').place!(first_stage, 0) }
    let!(:task_b) { create(:crm_task, funnel: funnel, stage: first_stage, title: 'B').place!(first_stage, 1) }
    let!(:task_c) { create(:crm_task, funnel: funnel, stage: first_stage, title: 'C').place!(first_stage, 2) }

    it 'reorders cards inside a column' do
      task_c.place!(first_stage, 0)

      expect(positions(first_stage)).to eq([['C', 0], ['A', 1], ['B', 2]])
    end

    it 'moves a card to another column and closes the gap' do
      other = create(:crm_task, funnel: funnel, stage: second_stage, title: 'X').place!(second_stage, 0)

      task_a.place!(second_stage, 1)

      expect(positions(first_stage)).to eq([['B', 0], ['C', 1]])
      expect(positions(second_stage)).to eq([['X', 0], ['A', 1]])
      expect(other.reload.position).to eq(0)
    end

    it 'clamps positions beyond the end of the column' do
      task_a.place!(first_stage, 99)

      expect(positions(first_stage)).to eq([['B', 0], ['C', 1], ['A', 2]])
    end

    it 'renumbers the column when a card is removed' do
      task_b.remove!

      expect(positions(first_stage)).to eq([['A', 0], ['C', 1]])
    end
  end

  describe 'events' do
    it 'dispatches created, updated, stage changed and deleted events' do
      allow(Rails.configuration.dispatcher).to receive(:dispatch)
      task = create(:crm_task, funnel: funnel, stage: first_stage)
      task.update!(stage: second_stage)
      task.destroy!

      expect(Rails.configuration.dispatcher).to have_received(:dispatch)
        .with(Events::Types::CRM_TASK_CREATED, anything, hash_including(task: task))
      expect(Rails.configuration.dispatcher).to have_received(:dispatch)
        .with(Events::Types::CRM_TASK_UPDATED, anything, hash_including(task: task, changed_attributes: include('stage_id')))
      expect(Rails.configuration.dispatcher).to have_received(:dispatch)
        .with(Events::Types::CRM_TASK_STAGE_CHANGED, anything, hash_including(previous_stage: first_stage.push_event_data))
      expect(Rails.configuration.dispatcher).to have_received(:dispatch)
        .with(Events::Types::CRM_TASK_DELETED, anything, hash_including(funnel_id: funnel.id, task_data: include(id: task.id)))
    end

    it 'skips the stage changed event when the stage stays the same' do
      task = create(:crm_task, funnel: funnel, stage: first_stage)
      allow(Rails.configuration.dispatcher).to receive(:dispatch)

      task.update!(title: 'Outro título')

      expect(Rails.configuration.dispatcher).to have_received(:dispatch).with(Events::Types::CRM_TASK_UPDATED, anything, anything)
      expect(Rails.configuration.dispatcher).not_to have_received(:dispatch).with(Events::Types::CRM_TASK_STAGE_CHANGED, anything, anything)
    end
  end
end
