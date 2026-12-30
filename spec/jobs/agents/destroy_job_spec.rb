require 'rails_helper'

RSpec.describe Agents::DestroyJob do
  subject(:job) { described_class.perform_later(account, user) }

  let!(:account) { create(:account) }
  let(:user) { create(:user, account: account) }
  let(:team1) { create(:team, account: account) }
  let!(:inbox) { create(:inbox, account: account) }
  let(:store) { Conversations::UnreadCounts::FilteredCountStore }

  before do
    create(:team_member, team: team1, user: user)
    create(:inbox_member, inbox: inbox, user: user)
    create(:conversation, account: account, assignee: user, inbox: inbox)
  end

  it 'enqueues the job' do
    expect { job }.to have_enqueued_job(described_class)
      .with(account, user)
      .on_queue('low')
  end

  describe '#perform' do
    it 'remove inboxes, teams, and conversations when removed from account' do
      user.account_users.find_by(account: account).destroy!
      described_class.perform_now(account, user)

      user.reload
      expect(user.teams.length).to eq 0
      expect(user.inboxes.length).to eq 0
      expect(user.notification_settings.length).to eq 0
      expect(user.assigned_conversations.where(account: account).length).to eq 0
    end

    it 'keeps the notification setting when the user was added back before the job ran' do
      setting = user.notification_settings.find_by(account_id: account.id)

      described_class.perform_now(account, user)

      expect(setting.reload).to be_persisted
      expect(user.notification_settings.where(account_id: account.id).count).to eq 1
    end

    it 'removes the agent from CRM funnels and frees their cards' do
      funnel = create(:crm_funnel, :with_stages, account: account)
      create(:crm_funnel_member, funnel: funnel, user: user)
      funnel.update!(last_assigned_user: user)
      task = create(:crm_task, funnel: funnel, stage: funnel.stages.first, assignee: user)

      described_class.perform_now(account, user)

      expect(funnel.members.reload).to be_empty
      expect(funnel.reload.last_assigned_user_id).to be_nil
      expect(task.reload.assignee_id).to be_nil
    end

    it 'ends the invitations of the person and of the conversations left with nobody' do
      colleague = create(:user, account: account)
      create(:inbox_member, inbox: inbox, user: colleague)
      conversation = user.assigned_conversations.first
      asked = conversation.attendance_notices.create!(kind: 'invite', user: colleague, actor: user)
      theirs = create(:conversation, account: account, inbox: inbox, assignee: colleague)
      own = theirs.attendance_notices.create!(kind: 'invite', user: user, actor: colleague)

      described_class.perform_now(account, user)

      expect(asked.reload).to have_attributes(outcome: 'cancelled')
      expect(ConversationAttendanceNotice.exists?(own.id)).to be(false)
    end

    it 'invalidates saved filter snapshots when assigned conversations are unassigned' do
      account.enable_features!(:unread_count_for_filters)

      expect do
        described_class.perform_now(account, user)
      end.to change { store.conversation_version(account.id) }.by(1)
    end
  end
end
