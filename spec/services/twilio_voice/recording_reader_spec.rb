require 'rails_helper'

RSpec.describe TwilioVoice::RecordingReader do
  include_context 'with Twilio voice encryption'

  let(:channel) { create(:channel_twilio_voice) }
  let(:sids) { Array.new(2) { "RE#{SecureRandom.hex(16)}" } }
  let(:call) do
    create(:twilio_voice_call, inbox: channel.inbox, status: 'completed', recording_sid: sids.first, details: { 'recording_sids' => sids })
  end
  let!(:twilio) do
    sids.map do |sid|
      stub_request(:get, "https://api.twilio.com/2010-04-01/Accounts/#{channel.account_sid}/Recordings/#{sid}.mp3")
        .to_return(status: 200, body: 'da Twilio')
    end
  end

  before { call.recordings.attach(io: StringIO.new('nossa cópia'), filename: "#{sids.first}.mp3", identify: false) }

  it 'reads our copy, and Twilio only for the part not copied yet', :aggregate_failures do
    expect(described_class.new(call, part: 0).read.force_encoding('UTF-8')).to eq('nossa cópia')
    expect(described_class.new(call, part: 1).read).to eq('da Twilio')
    expect(twilio.first).not_to have_been_requested
  end

  it 'reads from Twilio when the storage does not answer' do
    allow(ActiveStorage::Blob.service).to receive(:download).and_raise(Errno::ECONNREFUSED)

    expect(described_class.new(call, part: 0).read).to eq('da Twilio')
  end

  it 'has nothing for a part that does not exist', :aggregate_failures do
    [-1, 2].each { |part| expect { described_class.new(call, part: part).read }.to raise_error(TwilioVoice::RecordingFetcher::Error) }
  end
end
