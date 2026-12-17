FactoryBot.define do
  factory :channel_twilio_voice, class: 'Channel::TwilioVoice' do
    sequence(:phone_number) { |n| "+55119#{format('%08d', n)}" }
    account_sid { "AC#{SecureRandom.hex(16)}" }
    auth_token { SecureRandom.hex(16) }
    api_key_sid { "SK#{SecureRandom.hex(16)}" }
    api_key_secret { SecureRandom.hex(16) }
    twiml_app_sid { "AP#{SecureRandom.hex(16)}" }
    account

    after(:create) do |channel|
      create(:inbox, channel: channel, account: channel.account, name: 'Ligações SP')
    end
  end
end
