# frozen_string_literal: true

FactoryBot.define do
  factory :mailbox_draft do
    account
    user { association :user, account: account }
    mode { 'new' }
    subject { 'Draft subject' }
    content { 'Draft body' }
  end
end
