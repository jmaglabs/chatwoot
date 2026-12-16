# frozen_string_literal: true

FactoryBot.define do
  factory :mailbox_thread_state do
    conversation
    account { conversation.account }
    folder { 'trash' }
    moved_at { Time.current }
  end
end
