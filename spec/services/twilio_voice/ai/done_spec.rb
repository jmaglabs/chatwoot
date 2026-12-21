require 'rails_helper'

RSpec.describe TwilioVoice::Ai::Done do
  include_context 'with Twilio voice encryption'

  let(:channel) { create(:channel_twilio_voice) }
  let(:started_at) { 2.minutes.ago.change(usec: 0) }

  def ai_call(ai_details = {}, status: 'in_progress')
    create(:twilio_voice_call, inbox: channel.inbox, status: status,
                               details: { 'ai' => { 'state' => 'finished', 'started_at' => started_at.to_i }.merge(ai_details) })
  end

  it 'hangs up a call the AI ended and counts it as answered when the AI started' do
    call = ai_call({ 'outcome' => 'ended' })

    expect(described_class.new(call).perform).to include('<Hangup')
    expect(call.reload.answered_at).to eq(started_at)
  end

  it 'hangs up when the caller left' do
    expect(described_class.new(ai_call({ 'outcome' => 'caller_hung_up' })).perform).to include('<Hangup')
  end

  it 'rings the agents once for a transfer, a failure or a stream that never saved a result' do
    [ai_call({ 'outcome' => 'handoff' }), ai_call({ 'outcome' => 'failed' }), ai_call({ 'state' => 'answering' })].each do |call|
      expect { described_class.new(call).perform }.to have_enqueued_job(TwilioVoice::RingTimeoutJob).with(call.id)

      expect(call.reload.status).to eq('ringing')
      expect(call.details.dig('ai', 'handed_off_at')).to be_present
      expect(described_class.new(call).perform).to include('<Conference', call.conference_name)
    end
  end

  it 'hangs up a call that is no longer live' do
    expect(described_class.new(ai_call({ 'outcome' => 'handoff' }, status: 'completed')).perform).to include('<Hangup')
  end
end
