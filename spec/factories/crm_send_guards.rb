# frozen_string_literal: true

FactoryBot.define do
  factory :crm_send_guard do
    inbox
    enabled { true }
    timezone { 'UTC' }

    after(:build) do |guard|
      guard.account ||= guard.inbox.account
    end
  end

  factory :crm_outbound_message do
    conversation
    content { 'Oi! Tudo bem?' }
    source_type { 'test' }
    status { :queued }
    scheduled_at { Time.current }

    after(:build) do |row|
      row.account ||= row.conversation.account
      row.inbox ||= row.conversation.inbox
    end
  end
end
