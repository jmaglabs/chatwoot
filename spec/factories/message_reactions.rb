FactoryBot.define do
  factory :message_reaction do
    message
    account { message.account }
    side { :customer }
    emoji { '👍' }
    confirmed_emoji { emoji }
    sequence(:source_id) { |n| "wamid.reaction-#{n}" }
    reacted_at { Time.current }
  end
end
