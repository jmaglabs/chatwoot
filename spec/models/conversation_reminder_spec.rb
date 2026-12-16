# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ConversationReminder do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:agent) { create(:user, account: account, role: :agent) }

  before do
    create(:inbox_member, inbox: conversation.inbox, user: agent)
  end

  describe 'associations' do
    it { is_expected.to belong_to(:account) }
    it { is_expected.to belong_to(:conversation) }
    it { is_expected.to belong_to(:user) }
    it { is_expected.to belong_to(:created_by).class_name('User').optional }
    it { is_expected.to have_many(:notifications).dependent(:destroy) }
  end

  describe 'validations' do
    it 'accepts a reminder between 1 minute and 366 days ahead' do
      reminder = build(:conversation_reminder, conversation: conversation, target_user: agent, remind_at: 2.hours.from_now)

      expect(reminder).to be_valid
    end

    it 'rejects a reminder less than 1 minute ahead' do
      reminder = build(:conversation_reminder, conversation: conversation, target_user: agent, remind_at: 30.seconds.from_now)

      expect(reminder).not_to be_valid
      expect(reminder.errors.full_messages.join).to include('at least 1 minute')
    end

    it 'rejects a reminder more than 366 days ahead' do
      reminder = build(:conversation_reminder, conversation: conversation, target_user: agent, remind_at: 367.days.from_now)

      expect(reminder).not_to be_valid
      expect(reminder.errors.full_messages.join).to include('366 days')
    end

    it 'checks the time window again when rescheduled' do
      reminder = create(:conversation_reminder, conversation: conversation, target_user: agent)

      expect(reminder.update(remind_at: 10.seconds.from_now)).to be(false)
      expect(reminder.errors.full_messages.join).to include('at least 1 minute')
    end

    it 'limits the note to 500 characters' do
      reminder = build(:conversation_reminder, conversation: conversation, target_user: agent, note: 'a' * 501)

      expect(reminder).not_to be_valid
      expect(reminder.errors[:note]).to be_present
    end

    it 'requires the target user to see the conversation' do
      outsider = create(:user, account: account, role: :agent)
      reminder = build(:conversation_reminder, conversation: conversation, target_user: outsider)

      expect(reminder).not_to be_valid
      expect(reminder.errors.full_messages.join).to include('does not have access')
    end

    it 'allows an administrator without inbox membership as target' do
      admin = create(:user, account: account, role: :administrator)
      reminder = build(:conversation_reminder, conversation: conversation, target_user: admin)

      expect(reminder).to be_valid
    end

    it 'rejects a target user from another account' do
      other_account_user = create(:user, account: create(:account), role: :administrator)
      reminder = build(:conversation_reminder, conversation: conversation, target_user: other_account_user)

      expect(reminder).not_to be_valid
    end

    it 'caps pending reminders at 50 per conversation' do
      create_list(:conversation_reminder, 50, conversation: conversation, target_user: agent, created_by: agent)
      extra = build(:conversation_reminder, conversation: conversation, target_user: agent, created_by: agent)

      expect(extra).not_to be_valid
      expect(extra.errors.full_messages.join).to include('50 pending')
    end

    it 'does not count done or cancelled reminders toward the cap' do
      create_list(:conversation_reminder, 50, conversation: conversation, target_user: agent, created_by: agent)
      done = create(:conversation_reminder, conversation: conversation, target_user: agent, created_by: agent,
                                            status: :done, completed_at: Time.current)
      cancelled = create(:conversation_reminder, conversation: conversation, target_user: agent, created_by: agent,
                                                 status: :cancelled, cancelled_reason: 'no_access')

      expect(done).to be_persisted
      expect(cancelled).to be_persisted
    end
  end

  describe 'rescheduling' do
    it 'resets status, notified_at and armed_at when remind_at changes' do
      reminder = create(:conversation_reminder, conversation: conversation, target_user: agent, created_by: agent,
                                                status: :notified, notified_at: 5.minutes.ago, armed_at: 1.hour.ago)

      freeze_time do
        reminder.update!(remind_at: 3.hours.from_now)

        expect(reminder.reload).to be_scheduled
        expect(reminder.notified_at).to be_nil
        expect(reminder.armed_at).to eq(Time.current)
      end
    end
  end

  describe 'scopes' do
    it 'separates pending from finished reminders' do
      scheduled = create(:conversation_reminder, conversation: conversation, target_user: agent)
      notified = create(:conversation_reminder, conversation: conversation, target_user: agent, status: :notified)
      done = create(:conversation_reminder, conversation: conversation, target_user: agent, status: :done)
      cancelled = create(:conversation_reminder, conversation: conversation, target_user: agent, status: :cancelled)

      expect(described_class.pending).to contain_exactly(scheduled, notified)
      expect(described_class.finished).to contain_exactly(done, cancelled)
    end
  end

  describe '#manageable_by?' do
    it 'allows the creator, the target and account administrators' do
      creator = create(:user, account: account, role: :agent)
      target = create(:user, account: account, role: :agent)
      other = create(:user, account: account, role: :agent)
      admin = create(:user, account: account, role: :administrator)
      reminder = build(:conversation_reminder, conversation: conversation, target_user: target, created_by: creator)

      expect(reminder.manageable_by?(creator)).to be(true)
      expect(reminder.manageable_by?(target)).to be(true)
      expect(reminder.manageable_by?(other)).to be(false)
      expect(reminder.manageable_by?(other, admin.account_users.first)).to be(true)
    end
  end

  describe '#push_event_data' do
    it 'returns the reminder fields with user and creator' do
      reminder = create(:conversation_reminder, conversation: conversation, target_user: agent, created_by: agent,
                                                note: 'Ligar amanhã')

      data = reminder.push_event_data

      expect(data).to include(id: reminder.id, note: 'Ligar amanhã', remind_at: reminder.remind_at, status: 'scheduled')
      expect(data[:user]).to include(id: agent.id, name: agent.name)
      expect(data[:created_by]).to include(id: agent.id, name: agent.name)
    end
  end
end
