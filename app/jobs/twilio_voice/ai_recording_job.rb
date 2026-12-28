# Recording of the part of a call that the AI answers, when the inbox records calls (recording_enabled).
# The agents' part is recorded by the conference (TwilioVoice::Twiml); the AI talks through a Media Stream,
# so its part is a call recording started by REST once the AI session is open (TwilioVoice::Ai::Bridge):
#
#   TwilioVoice::AiRecordingJob.perform_later(call.id, 'start')  # the AI picked up (or came back to take a message)
#   TwilioVoice::AiRecordingJob.perform_later(call.id, 'stop')   # the AI passed the call on (TwilioVoice::Ai::Done)
#
# The finished file reaches the usual recording callback (TwilioVoice::StatusUpdate#recording), so it shows
# with the other recordings of the call, and is copied to our storage. A Twilio error never touches the call.
class TwilioVoice::AiRecordingJob < ApplicationJob
  queue_as :high

  def perform(call_id, action)
    @call = TwilioVoiceCall.find_by(id: call_id)
    return if @call.nil? || !@call.channel.recording_enabled? || @call.main_call_sid.blank?

    action.to_s == 'stop' ? stop : start
  rescue Twilio::REST::TwilioError => e
    Rails.logger.warn("[TWILIO_VOICE_AI] recording #{action} failed call_id=#{call_id}: #{e.message}")
  end

  private

  def ai
    @call.details['ai'].to_h
  end

  def start
    return unless @call.in_progress? && @call.agent_id.nil? && ai['state'] == 'answering' && ai['recording_sid'].blank?

    recording = calls.recordings.create(recording_status_callback: @call.channel.callback_url('recording', @call),
                                        recording_status_callback_event: ['completed'], recording_channels: 'dual')
    @call.with_lock { @call.update!(details: @call.details.merge('ai' => ai.merge('recording_sid' => recording.sid))) }
  end

  def stop
    sid = ai['recording_sid']
    calls.recordings(sid).update(status: 'stopped') if sid.present?
  end

  def calls
    @call.channel.rest_client.calls(@call.main_call_sid)
  end
end
