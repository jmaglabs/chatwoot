# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ConversationReminders::TriggerDueJob do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:agent) { create(:user, account: account, role: :administrator) }

  it 'enqueues only due scheduled reminders' do
    due = travel_to(10.minutes.ago) do
      create(:conversation_reminder, conversation: conversation, target_user: agent, created_by: agent,
                                     remind_at: 5.minutes.from_now)
    end
    future = create(:conversation_reminder, conversation: conversation, target_user: agent, created_by: agent,
                                            remind_at: 1.hour.from_now)
    notified = travel_to(10.minutes.ago) do
      create(:conversation_reminder, conversation: conversation, target_user: agent, created_by: agent,
                                     remind_at: 5.minutes.from_now, status: :notified, notified_at: 5.minutes.ago)
    end
    cancelled = travel_to(10.minutes.ago) do
      create(:conversation_reminder, conversation: conversation, target_user: agent, created_by: agent,
                                     remind_at: 5.minutes.from_now, status: :cancelled, cancelled_reason: 'no_access')
    end

    clear_enqueued_jobs
    described_class.perform_now

    expect(ConversationReminders::NotifyJob).to have_been_enqueued.with(due.id).on_queue('medium').exactly(:once)
    expect(ConversationReminders::NotifyJob).not_to have_been_enqueued.with(future.id)
    expect(ConversationReminders::NotifyJob).not_to have_been_enqueued.with(notified.id)
    expect(ConversationReminders::NotifyJob).not_to have_been_enqueued.with(cancelled.id)
  end
end
