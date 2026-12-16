# Safety net when Meta's terminate webhook never arrives: a call still ringing (or stuck
# in pre-accept) after the answer window is closed as missed and the agents stop ringing.
class Whatsapp::VoiceCalls::RingTimeoutJob < ApplicationJob
  queue_as :high

  def perform(call_id)
    call = WhatsappVoiceCall.find_by(id: call_id)
    return if call.blank?

    changed = call.with_lock do
      next false unless call.ringing? || call.accepting?

      call.update!(status: 'missed', ended_at: Time.zone.now, sdp_offer: nil)
      true
    end
    Whatsapp::VoiceCalls::Notifier.new(call).updated! if changed
  end
end
