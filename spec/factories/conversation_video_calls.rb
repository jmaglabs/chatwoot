FactoryBot.define do
  factory :conversation_video_call do
    conversation
    account { conversation.account }
    expires_at { 30.minutes.from_now }
  end
end
