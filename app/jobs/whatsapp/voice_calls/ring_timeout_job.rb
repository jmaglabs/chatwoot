# Safety net when Meta's terminate webhook never arrives:
#   inbound:  a call still ringing (or stuck in pre-accept) after the answer window is closed as missed;
#   outbound: a call the customer did not pick up within the dial window is ended at Meta and logged
#             as not answered.
# The agents stop ringing / "Chamando…" through the updated event.
class Whatsapp::VoiceCalls::RingTimeoutJob < ApplicationJob
  queue_as :high

  def perform(call_id)
    call = WhatsappVoiceCall.find_by(id: call_id)
    return if call.blank?

    return unless close_unanswered(call)

    terminate_at_meta(call) if call.outbound?
    Whatsapp::VoiceCalls::Notifier.new(call).updated!
  end

  private

  def close_unanswered(call)
    call.with_lock do
      next false unless call.ringing? || call.accepting? || call.dialing?

      attrs = { status: 'missed', ended_at: Time.zone.now, sdp_offer: nil }
      attrs[:sdp_answer] = nil if call.outbound?
      call.update!(attrs)
      true
    end
  end

  def terminate_at_meta(call)
    return if call.provider_call_id.start_with?('pending-')

    Whatsapp::VoiceCalls::ApiClient.new(call.inbox.channel).terminate(call.provider_call_id)
  rescue Whatsapp::VoiceCalls::ApiClient::Error => e
    Rails.logger.warn("[WHATSAPP_VOICE_CALL] dial timeout terminate failed call_id=#{call.id}: #{e.message}")
  end
end
