# Handles the `calls` webhook field of a WhatsApp Cloud API inbox (user-initiated calls only).
#
#   connect   -> stores the call with Meta's SDP offer, finds/creates contact and conversation,
#                logs it in the conversation and rings the agents of the inbox.
#   terminate -> closes the call: completed (with duration), missed, rejected or failed.
#
# Contact resolution reuses the message identity rules (phone number, BSUID, parent BSUID),
# since a call object carries the same `from`, `from_user_id` and `from_parent_user_id` keys.
class Whatsapp::VoiceCalls::WebhookService < Whatsapp::IncomingMessageBaseService
  def perform
    call_payload = calls_data.first
    return if call_payload.blank?
    return unless call_payload[:direction].blank? || call_payload[:direction].to_s.casecmp?('USER_INITIATED')

    case call_payload[:event].to_s
    when 'connect' then handle_connect(call_payload)
    when 'terminate' then handle_terminate(call_payload)
    end
  end

  # The identity helpers read `messages_data.first`; for calls that is the call object.
  def messages_data
    @messages_data ||= calls_data
  end

  private

  def calls_data
    Array(processed_params&.dig(:calls))
  end

  def processed_params
    @processed_params ||= params.dig(:entry, 0, :changes, 0, :value)
  end

  def handle_connect(call_payload)
    return unless inbox.channel.try(:receive_voice_calls?)
    return if WhatsappVoiceCall.exists?(provider_call_id: call_payload[:id])

    set_contact
    return if @contact.blank? || @contact.blocked?

    call = nil
    ActiveRecord::Base.transaction do
      set_conversation
      call = WhatsappVoiceCall.create!(
        account: inbox.account, inbox: inbox, contact: @contact, conversation: @conversation,
        provider_call_id: call_payload[:id], status: 'ringing',
        sdp_offer: call_payload.dig(:session, :sdp), details: connect_details(call_payload)
      )
    end
    Whatsapp::VoiceCalls::Notifier.new(call).ringing!
    Whatsapp::VoiceCalls::RingTimeoutJob.set(wait: WhatsappVoiceCall::RING_WINDOW + 10.seconds).perform_later(call.id)
  rescue ActiveRecord::RecordNotUnique
    nil
  end

  def handle_terminate(call_payload)
    call = WhatsappVoiceCall.find_by(provider_call_id: call_payload[:id], inbox_id: inbox.id)
    return if call.blank?

    call.with_lock do
      apply_terminate(call, call_payload)
      call.save!
    end
    Whatsapp::VoiceCalls::Notifier.new(call).updated!
  end

  def apply_terminate(call, call_payload)
    call.meta_status = Array(call_payload[:status]).first.to_s.upcase
    apply_error(call, call_payload)
    call.ended_at = epoch(call_payload[:end_time]) || Time.zone.now
    call.duration_seconds = call_payload[:duration].to_i if call_payload[:duration].present?
    call.answered_at ||= epoch(call_payload[:start_time])
    call.status = final_status(call, call.meta_status)
    call.sdp_offer = nil
  end

  def apply_error(call, call_payload)
    error = Array(processed_params[:errors]).first || Array(call_payload[:errors]).first
    return if error.blank?

    call.error_code = error[:code] if error[:code].present?
    call.error_message = (error.dig(:error_data, :details).presence || error[:message]).to_s.truncate(250)
  end

  def final_status(call, meta_status)
    return call.status if call.rejected? || call.missed?
    return 'missed' if call.ringing? || call.answered_at.blank?

    meta_status == 'FAILED' && call.duration_seconds.to_i.zero? ? 'failed' : 'completed'
  end

  def connect_details(call_payload)
    {
      'from' => call_payload[:from], 'from_user_id' => call_payload[:from_user_id],
      'deeplink_payload' => call_payload[:deeplink_payload], 'cta_payload' => call_payload[:cta_payload]
    }.compact
  end

  def epoch(value)
    return if value.blank?

    Time.zone.at(value.to_i)
  end
end
