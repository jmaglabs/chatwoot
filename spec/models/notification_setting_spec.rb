# frozen_string_literal: true

require 'rails_helper'

RSpec.describe NotificationSetting do
  context 'with associations' do
    it { is_expected.to belong_to(:account) }
    it { is_expected.to belong_to(:user) }
  end

  describe '.for_member' do
    let(:account) { create(:account) }
    let(:user) { create(:user, account: account) }

    it 'returns the existing setting' do
      existing = user.notification_settings.find_by(account_id: account.id)

      expect(described_class.for_member(user, account)).to eq(existing)
    end

    it 'creates the defaults for a member without a setting' do
      user.notification_settings.where(account_id: account.id).destroy_all

      setting = described_class.for_member(user, account)

      expect(setting).to be_persisted
      expect(setting.selected_email_flags).to match_array(described_class::DEFAULT_EMAIL_FLAGS)
      expect(setting.selected_push_flags).to match_array(described_class::DEFAULT_PUSH_FLAGS)
    end

    it 'tells a new member when a colleague takes their conversation' do
      user.notification_settings.where(account_id: account.id).destroy_all

      setting = described_class.for_member(user, account)

      expect(setting.email_conversation_taken_over).to be(true)
      expect(setting.push_conversation_taken_over).to be(true)
      expect(setting.email_conversation_invite).to be(true)
      expect(setting.push_conversation_invite).to be(true)
    end

    it 'keeps the bit the migration turns on for the existing members' do
      require Rails.root.join('db/migrate/20270218110000_turn_on_conversation_taken_over_notifications.rb')
      setting = described_class.new(email_flags: 0, push_flags: 0)
      setting.selected_email_flags = [:email_conversation_taken_over]
      setting.selected_push_flags = [:push_conversation_taken_over]

      expect(setting.email_flags).to eq(TurnOnConversationTakenOverNotifications::TAKEN_OVER_BIT)
      expect(setting.push_flags).to eq(TurnOnConversationTakenOverNotifications::TAKEN_OVER_BIT)
    end

    it 'keeps the bit the migration of the invitations turns on' do
      require Rails.root.join('db/migrate/20270313100000_create_conversation_attendance_notices.rb')
      setting = described_class.new(email_flags: 0, push_flags: 0)
      setting.selected_email_flags = [:email_conversation_invite]
      setting.selected_push_flags = [:push_conversation_invite]

      expect([setting.email_flags, setting.push_flags]).to all(eq(CreateConversationAttendanceNotices::INVITE_BIT))
    end

    it 'creates nothing for a user outside the account' do
      outsider = create(:user)

      expect(described_class.for_member(outsider, account)).to be_nil
      expect(outsider.notification_settings.count).to eq 0
    end

    it 'returns the setting another request created first' do
      existing = user.notification_settings.find_by(account_id: account.id)

      expect(described_class.create_default_for(user, account)).to eq(existing)
      expect(user.notification_settings.where(account_id: account.id).count).to eq 1
    end
  end

  describe 'conversation reminder flags' do
    let(:account) { create(:account) }
    let(:user) { create(:user, account: account) }
    let(:setting) { user.notification_settings.find_by(account_id: account.id) }

    it 'are off by default for existing and new settings' do
      expect(setting.email_conversation_reminder?).to be(false)
      expect(setting.push_conversation_reminder?).to be(false)
    end

    it 'includes the new flags' do
      expect(described_class::EMAIL_NOTIFICATION_FLAGS).to include(10 => :email_conversation_reminder)
      expect(described_class::PUSH_NOTIFICATION_FLAGS).to include(10 => :push_conversation_reminder)
    end
  end
end
