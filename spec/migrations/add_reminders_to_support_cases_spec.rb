# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('db/migrate/20270123100000_add_reminders_to_support_cases')

RSpec.describe AddRemindersToSupportCases do
  subject(:migration) { described_class.new }

  let(:account_user) { create(:account_user) }
  let(:setting) { account_user.user.notification_settings.find_by(account_id: account_user.account_id) }

  it 'turns on the case notifications of the people already in an account and keeps the others' do
    setting.update!(selected_email_flags: %i[email_conversation_mention], selected_push_flags: [])

    ActiveRecord::Migration.suppress_messages do
      migration.down
      migration.up
    end
    SupportCase.reset_column_information

    expect(setting.reload.selected_email_flags).to contain_exactly(:email_conversation_mention, :email_support_case_opened,
                                                                   :email_support_case_stale)
    expect(setting.selected_push_flags).to contain_exactly(:push_support_case_opened, :push_support_case_stale)
    expect(SupportCase.column_names).to include('reminders_sent', 'last_reminded_at')
  end
end
