# frozen_string_literal: true

FactoryBot.define do
  factory :mailbox_star do
    conversation
    account { conversation.account }
    user { association :user, account: account }
  end
end
