require 'rails_helper'

RSpec.describe TwilioVoice::RecordingFetcher do
  include_context 'with Twilio voice encryption'

  let(:channel) { create(:channel_twilio_voice) }
  let(:sid) { "RE#{SecureRandom.hex(16)}" }
  let(:call) { create(:twilio_voice_call, inbox: channel.inbox, status: 'completed', recording_sid: sid) }
  let(:url) { "https://api.twilio.com/2010-04-01/Accounts/#{channel.account_sid}/Recordings/#{sid}.mp3" }

  it 'follows a redirect without sending the API key to the other host', :aggregate_failures do
    stub_request(:get, url).to_return(status: 307, headers: { 'Location' => 'https://media.example.com/a.mp3' })
    media = stub_request(:get, 'https://media.example.com/a.mp3').with { |request| request.headers['Authorization'].nil? }
                                                                 .to_return(status: 200, body: 'ID3')

    expect(described_class.new(call).fetch).to eq('ID3')
    expect(media).to have_been_requested.once
  end

  it 'refuses a redirect that is not https or never ends', :aggregate_failures do
    ['http://media.example.com/a.mp3', 'https://exa mple/', url].each do |location|
      stub_request(:get, url).to_return(status: 302, headers: { 'Location' => location })
      expect { described_class.new(call).fetch }.to raise_error(described_class::Error, 'bad_redirect')
    end
  end
end
