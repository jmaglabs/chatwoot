# Safety net of a Twilio call nobody picked up:
#   inbound `ringing` after ring_seconds, or `accepting` when the agent's browser never joined:
#     the customer hears a short message and the call ends (REST update of the customer leg), logged as missed;
#     a call the AI passed on goes back to the AI to take a message instead, when the inbox wants it
#     (TwilioVoice::Ai::Message); a call routed by the "Menu de atendimento" goes to the voicemail when the inbox
#     wants it (TwilioVoice::MenuFlow#no_answer!);
#   outbound `dialing` when the browser never reached the TwiML App, or the customer leg hung:
#     the call is closed as missed (and ended at Twilio when it exists).
# The agents' ringer and "Chamando…" stop through the updated event.
class TwilioVoice::RingTimeoutJob < ApplicationJob
  queue_as :high

  def perform(call_id)
    call = TwilioVoiceCall.find_by(id: call_id)
    return if call.blank? || !stale?(call)
    return if call.ringing? && taken_for_message?(call)
    return unless call.finish!(status: 'missed')

    end_at_twilio(call)
    TwilioVoice::Notifier.new(call).updated!
  end

  private

  def taken_for_message?(call)
    TwilioVoice::Ai::Message.new(call).start! || TwilioVoice::MenuFlow.new(call).no_answer!
  end

  def stale?(call)
    return false if call.answered_at.present?

    case call.status
    when 'ringing' then call.ringing_since <= call.channel.ring_seconds.seconds.ago + 1.second
    when 'accepting' then accepted_at(call) <= TwilioVoiceCall::ACCEPT_WINDOW.ago + 1.second
    when 'dialing' then true
    else false
    end
  end

  def accepted_at(call)
    Time.zone.at(call.details['accepted_at'].to_i)
  end

  def end_at_twilio(call)
    sid = call.main_call_sid
    return if sid.blank?

    twilio_call = call.channel.rest_client.calls(sid)
    if call.inbound?
      twilio_call.update(twiml: TwilioVoice::Twiml.unavailable(TwilioVoice::Notifier.new(call).locale))
    else
      twilio_call.update(status: 'completed')
    end
  rescue Twilio::REST::TwilioError => e
    Rails.logger.warn("[TWILIO_VOICE] timeout hang-up failed call_id=#{call.id}: #{e.message}")
  end
end
