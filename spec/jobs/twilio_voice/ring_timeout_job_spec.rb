require 'rails_helper'

RSpec.describe TwilioVoice::RingTimeoutJob do
  include_context 'with Twilio voice encryption'

  let(:channel) { create(:channel_twilio_voice, ring_seconds: 20) }
  let(:inbox) { channel.inbox }
  let(:calls_url) { "https://api.twilio.com/2010-04-01/Accounts/#{channel.account_sid}/Calls" }

  it 'plays the unavailable message to a customer nobody answered and logs a missed call' do
    call = create(:twilio_voice_call, inbox: inbox, provider_call_id: 'CAwaiting', created_at: 25.seconds.ago)
    redirect = stub_request(:post, "#{calls_url}/CAwaiting.json")
               .with { |request| URI.decode_www_form(request.body).to_h['Twiml'].to_s.include?('<Hangup') }
               .to_return(status: 200, body: { sid: 'CAwaiting' }.to_json)

    described_class.perform_now(call.id)

    expect(redirect).to have_been_requested
    expect(call.reload.status).to eq('missed')
  end

  it 'leaves a call that is still within the ring time' do
    call = create(:twilio_voice_call, inbox: inbox, created_at: 5.seconds.ago)

    described_class.perform_now(call.id)

    expect(call.reload.status).to eq('ringing')
  end

  it 'counts the ring time of a call the AI passed on from the transfer, not from the start of the call' do
    call = create(:twilio_voice_call, inbox: inbox, created_at: 3.minutes.ago,
                                      details: { 'ai' => { 'started_at' => 3.minutes.ago.to_i, 'handed_off_at' => 5.seconds.ago.to_i } })

    described_class.perform_now(call.id)

    expect(call.reload.status).to eq('ringing')
  end

  it 'gives a call the AI passed on back to the AI to take a message when nobody picked it up' do
    call = create(:twilio_voice_call, inbox: inbox, provider_call_id: 'CAai', created_at: 3.minutes.ago)
    message = instance_double(TwilioVoice::Ai::Message, start!: true)
    allow(TwilioVoice::Ai::Message).to receive(:new).with(call).and_return(message)

    described_class.perform_now(call.id)

    expect(message).to have_received(:start!)
    expect(call.reload.status).to eq('ringing')
  end

  it 'closes an accepted call whose agent never joined' do
    call = create(:twilio_voice_call, inbox: inbox, provider_call_id: 'CAaccepted', status: 'accepting',
                                      details: { 'accepted_at' => 40.seconds.ago.to_i })
    stub_request(:post, "#{calls_url}/CAaccepted.json").to_return(status: 200, body: { sid: 'CAaccepted' }.to_json)

    described_class.perform_now(call.id)

    expect(call.reload.status).to eq('missed')
  end

  it 'closes an outbound call the browser never connected, without calling Twilio' do
    call = create(:twilio_voice_call, inbox: inbox, direction: 'outbound', status: 'dialing', provider_call_id: 'pending-x')

    described_class.perform_now(call.id)

    expect(call.reload.status).to eq('missed')
  end

  it 'does not touch an answered call' do
    call = create(:twilio_voice_call, inbox: inbox, status: 'in_progress', answered_at: 1.minute.ago, created_at: 2.minutes.ago)

    described_class.perform_now(call.id)

    expect(call.reload.status).to eq('in_progress')
  end
end
