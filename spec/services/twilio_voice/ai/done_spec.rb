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

  it 'stops the recording of the AI part when it passes the call on' do
    call = ai_call({ 'outcome' => 'handoff', 'recording_sid' => 'RE1' })

    expect { described_class.new(call).perform }.to have_enqueued_job(TwilioVoice::AiRecordingJob).with(call.id, 'stop')
    expect { described_class.new(ai_call({ 'outcome' => 'handoff' })).perform }.not_to have_enqueued_job(TwilioVoice::AiRecordingJob)
  end

  it 'hangs up a call that is no longer live' do
    expect(described_class.new(ai_call({ 'outcome' => 'handoff' }, status: 'completed')).perform).to include('<Hangup')
  end

  describe 'taking a message after a transfer nobody answered' do
    def message_call(outcome)
      ai_call({ 'outcome' => outcome, 'mode' => 'message', 'handed_off_at' => 1.minute.ago.to_i })
    end

    it 'hangs up after the message, without ringing the agents again' do
      %w[ended caller_hung_up].each do |outcome|
        call = message_call(outcome)

        expect { expect(described_class.new(call).perform).to include('<Hangup') }.not_to have_enqueued_job(TwilioVoice::RingTimeoutJob)
        expect(call.reload).to have_attributes(status: 'in_progress', answered_at: nil)
      end
    end

    it 'plays the unavailable message when the AI could not take it' do
      expect(described_class.new(message_call('failed')).perform).to include('<Say', '<Hangup')
    end
  end
end
