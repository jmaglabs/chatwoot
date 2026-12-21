# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('db/migrate/20270204100000_turn_on_missed_call_notices')

RSpec.describe TurnOnMissedCallNotices do
  include_context 'with Twilio voice encryption'

  let(:account_user) { create(:account_user) }
  let(:setting) { account_user.user.notification_settings.find_by(account_id: account_user.account_id) }

  def migrate
    ActiveRecord::Migration.suppress_messages { described_class.new.up }
  end

  it 'turns on the missed call notice where the person heard about new conversations, the same way' do
    create(:channel_twilio_voice, account: account_user.account)
    setting.update!(selected_email_flags: %i[email_conversation_creation email_conversation_mention],
                    selected_push_flags: %i[push_conversation_mention])

    2.times { migrate }

    expect(setting.reload.selected_email_flags).to contain_exactly(:email_conversation_creation, :email_conversation_mention,
                                                                   :email_voice_call_missed)
    expect(setting.selected_push_flags).to contain_exactly(:push_conversation_mention)
  end

  it 'leaves accounts without a phone inbox as they are' do
    setting.update!(selected_push_flags: %i[push_conversation_creation])

    migrate

    expect(setting.reload.selected_push_flags).to contain_exactly(:push_conversation_creation)
  end
end
