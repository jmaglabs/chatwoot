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
