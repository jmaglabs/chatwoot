# frozen_string_literal: true

FactoryBot.define do
  factory :conversation_reminder do
    transient do
      target_user { nil }
    end

    conversation
    remind_at { 1.hour.from_now }
    armed_at { Time.current }
    note { 'Retomar esta conversa' }
    cancel_on_reply { false }

    after(:build) do |reminder, evaluator|
      reminder.account ||= reminder.conversation.account
      reminder.user ||= evaluator.target_user || create(:user, account: reminder.account, role: :administrator)
      reminder.created_by ||= reminder.user
      reminder.status = :scheduled if reminder.status.blank?
    end
  end
end
