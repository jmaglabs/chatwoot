# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ConversationReminders::NotifyJob do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:target) { create(:user, account: account, role: :agent) }
  let(:creator) { create(:user, account: account, role: :agent) }

  before do
    create(:inbox_member, inbox: conversation.inbox, user: target)
    create(:inbox_member, inbox: conversation.inbox, user: creator)
  end

  def create_due_reminder(**attrs)
    travel_to(10.minutes.ago) do
      create(:conversation_reminder, conversation: conversation, target_user: target, created_by: creator,
                                     remind_at: 5.minutes.from_now, **attrs)
    end
  end

  it 'creates exactly one notification when the job runs twice' do
    reminder = create_due_reminder

    expect { described_class.perform_now(reminder.id) }.to change {
      target.notifications.where(notification_type: :conversation_reminder).count
    }.by(1)
    notification = target.notifications.find_by(notification_type: :conversation_reminder)
    expect(notification.primary_actor).to eq(conversation)
    expect(notification.secondary_actor).to eq(reminder)
    expect(reminder.reload).to be_notified
    expect(reminder.notified_at).to be_present

    expect { described_class.perform_now(reminder.id) }.not_to(change do
      target.notifications.where(notification_type: :conversation_reminder).count
    end)
  end

  it 'skips a reminder rescheduled after enqueue' do
    reminder = create_due_reminder
    reminder.update!(remind_at: 2.hours.from_now)

    expect { described_class.perform_now(reminder.id) }.not_to(change { target.notifications.count })
    expect(reminder.reload).to be_scheduled
  end

  it 'skips a reminder that is not due yet' do
    reminder = create(:conversation_reminder, conversation: conversation, target_user: target, created_by: creator,
                                              remind_at: 1.hour.from_now)

    expect { described_class.perform_now(reminder.id) }.not_to(change { target.notifications.count })
    expect(reminder.reload).to be_scheduled
  end

  it 'cancels when the customer replied after arming and cancel_on_reply is on' do
    reminder = create_due_reminder(cancel_on_reply: true, armed_at: 10.minutes.ago)
    create(:message, conversation: conversation, account: account, message_type: :incoming, sender: conversation.contact)

    expect { described_class.perform_now(reminder.id) }.not_to(change { target.notifications.count })
    expect(reminder.reload).to be_cancelled
    expect(reminder.cancelled_reason).to eq('customer_replied')
  end

  it 'does not cancel when the incoming message was created before arming' do
    travel_to(20.minutes.ago) do
      create(:message, conversation: conversation, account: account, message_type: :incoming, sender: conversation.contact)
    end
    reminder = create_due_reminder(cancel_on_reply: true, armed_at: 10.minutes.ago)

    expect { described_class.perform_now(reminder.id) }.to change { target.notifications.count }.by(1)
    expect(reminder.reload).to be_notified
  end

  it 'cancels when the target lost access to the conversation' do
    reminder = create_due_reminder
    InboxMember.find_by(inbox: conversation.inbox, user: target).destroy!

    expect { described_class.perform_now(reminder.id) }.not_to(change { target.notifications.count })
    expect(reminder.reload).to be_cancelled
    expect(reminder.cancelled_reason).to eq('no_access')
  end

  it 'still notifies when the contact is blocked' do
    reminder = create_due_reminder
    conversation.contact.update!(blocked: true)

    expect { described_class.perform_now(reminder.id) }.to change { target.notifications.count }.by(1)
    expect(reminder.reload).to be_notified
  end

  it 'ignores a reminder that was deleted' do
    reminder = create_due_reminder
    reminder.destroy!

    expect { described_class.perform_now(reminder.id) }.not_to raise_error
  end
end
