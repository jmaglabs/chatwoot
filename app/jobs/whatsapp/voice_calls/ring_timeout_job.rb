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

    return unless close_unanswered(call, problem: silent_dial_problem(call))

    terminate_at_meta(call) if call.outbound?
    Whatsapp::VoiceCalls::Notifier.new(call).updated!
  end

  private

  # Meta took the call but never sent an event about it: the number may be tied to another calling system (SIP).
  def silent_dial_problem(call)
    return unless call.dialing? && call.meta_status.blank?

    'sip_active' if Whatsapp::VoiceCalls::SipStatus.active_at_meta?(call.inbox.channel)
  end

  def close_unanswered(call, problem: nil)
    call.with_lock do
      next false unless call.ringing? || call.accepting? || call.dialing?

      attrs = { status: 'missed', ended_at: Time.zone.now, sdp_offer: nil }
      attrs[:details] = call.details.merge('problem' => problem) if problem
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
