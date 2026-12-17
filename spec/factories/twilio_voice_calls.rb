FactoryBot.define do
  factory :twilio_voice_call do
    inbox { create(:channel_twilio_voice).inbox }
    account { inbox.account }
    sequence(:provider_call_id) { |n| "CA#{format('%032x', n)}" }
    customer_call_sid { direction == 'inbound' ? provider_call_id : nil }
    direction { 'inbound' }
    status { 'ringing' }
    from_number { '+5511912345678' }
    to_number { inbox.channel.phone_number }
    conference_name { "cw-#{SecureRandom.hex(12)}" }
  end
end
