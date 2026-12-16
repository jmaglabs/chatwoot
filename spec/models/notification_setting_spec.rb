# frozen_string_literal: true

require 'rails_helper'

RSpec.describe NotificationSetting do
  context 'with associations' do
    it { is_expected.to belong_to(:account) }
    it { is_expected.to belong_to(:user) }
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
