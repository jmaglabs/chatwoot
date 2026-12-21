require 'rails_helper'

RSpec.describe TwilioVoice::AiRecordingJob do
  include_context 'with Twilio voice encryption'

  let(:channel) { create(:channel_twilio_voice, recording_enabled: true) }
  let(:recordings_url) { "https://api.twilio.com/2010-04-01/Accounts/#{channel.account_sid}/Calls/CAai/Recordings" }
  let(:call) do
    create(:twilio_voice_call, inbox: channel.inbox, status: 'in_progress', provider_call_id: 'CAai', customer_call_sid: 'CAai',
                               details: { 'ai' => { 'state' => 'answering', 'started_at' => Time.current.to_i } })
  end

  around { |example| with_modified_env(FRONTEND_URL: 'https://chat.example.com') { example.run } }

  it 'records the AI part of the call in two channels, with the usual recording callback' do
    create_recording = stub_request(:post, "#{recordings_url}.json")
                       .with(body: hash_including('RecordingChannels' => 'dual', 'RecordingStatusCallbackEvent' => 'completed',
                                                  'RecordingStatusCallback' => channel.callback_url('recording', call)))
                       .to_return(status: 201, body: { sid: 'RE0001', call_sid: 'CAai' }.to_json)

    described_class.perform_now(call.id, 'start')
    described_class.perform_now(call.id, 'start')

    expect(create_recording).to have_been_requested.once
    expect(call.reload.details.dig('ai', 'recording_sid')).to eq('RE0001')
  end

  it 'stops the recording when the AI passes the call on' do
    call.update!(details: call.details.deep_merge('ai' => { 'recording_sid' => 'RE0001' }))
    stop = stub_request(:post, "#{recordings_url}/RE0001.json").with(body: hash_including('Status' => 'stopped'))
                                                               .to_return(status: 200, body: { sid: 'RE0001' }.to_json)

    described_class.perform_now(call.id, 'stop')

    expect(stop).to have_been_requested
  end

  it 'does nothing when the inbox does not record, and survives a Twilio error' do
    channel.update!(recording_enabled: false)
    described_class.perform_now(call.id, 'start')

    channel.update!(recording_enabled: true)
    stub_request(:post, "#{recordings_url}.json").to_return(status: 400, body: { code: 21_220, message: 'Invalid state' }.to_json)
    expect { described_class.perform_now(call.id, 'start') }.not_to raise_error
    expect(call.reload.details.dig('ai', 'recording_sid')).to be_nil
  end
end
