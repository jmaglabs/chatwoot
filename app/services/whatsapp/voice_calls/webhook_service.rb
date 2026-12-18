# Handles the `calls` webhook field of a WhatsApp Cloud API inbox.
#
# User-initiated (customer calls the business):
#   connect   -> stores the call with Meta's SDP offer, finds/creates contact and conversation,
#                logs it in the conversation and rings the agents of the inbox.
#   terminate -> closes the call: completed (with duration), missed, rejected or failed.
#
# Business-initiated (an agent called the customer, see Whatsapp::VoiceCalls::Outbound):
#   connect   -> Meta's SDP answer for the agent's browser
#   statuses  -> RINGING / ACCEPTED (customer picked up) / REJECTED
#   terminate -> completed, not answered (missed), rejected or failed
# Outbound calls are matched by Meta's call id or by our biz_opaque_callback_data.
#
# Both directions, after the call ends (see WhatsappVoiceCallCaptures), in any order:
#   call_recording_available / call_transcript_available -> the file is downloaded in a job
#
# Contact resolution reuses the message identity rules (phone number, BSUID, parent BSUID),
# since a call object carries the same `from`, `from_user_id` and `from_parent_user_id` keys.
class Whatsapp::VoiceCalls::WebhookService < Whatsapp::IncomingMessageBaseService
  CALLBACK_PATTERN = /\Achatwoot-call-(\d+)\z/

  # Event => [our name for the file, where Meta's media object is in the payload].
  # Meta's page names the transcript event `call_transcription_available`, but the real one is `call_transcript_available`.
  CAPTURE_EVENTS = {
    'call_recording_available' => ['recording', [:call_recording, :audio]],
    'call_transcript_available' => ['transcript', [:call_transcript, :document]],
    'call_transcription_available' => ['transcript', [:call_transcript, :document]]
  }.freeze

  def perform
    return handle_call_statuses if call_statuses.present?
    return capture_events.each { |call_payload| handle_capture(call_payload) } if capture_events.present?

    call_payload = calls_data.first
    return if call_payload.blank?
    return handle_outbound(call_payload) if business_initiated?(call_payload)

    handle_inbound(call_payload)
  end

  # The identity helpers read `messages_data.first`; for calls that is the call object.
  def messages_data
    @messages_data ||= calls_data
  end

  private

  def calls_data
    Array(processed_params&.dig(:calls))
  end

  def call_statuses
    Array(processed_params&.dig(:statuses)).select { |status| status[:type].to_s == 'call' }
  end

  def capture_events
    @capture_events ||= calls_data.select { |call_payload| CAPTURE_EVENTS.key?(call_payload[:event].to_s) }
  end

  # Kept even when the switch is off by now: both sides heard the announcement of this call.
  def handle_capture(call_payload)
    kind, path = CAPTURE_EVENTS[call_payload[:event].to_s]
    media = call_payload.dig(*path)
    call = find_outbound_call(call_payload) || WhatsappVoiceCall.find_by(provider_call_id: call_payload[:id], inbox_id: inbox.id)
    return Rails.logger.info("[WHATSAPP_VOICE_CALL] #{kind} of an unknown call inbox_id=#{inbox.id}") if call.blank?
    return unless media.present? && call.expect_capture!(kind, media)

    Whatsapp::VoiceCalls::Notifier.new(call).captures_updated!
    Whatsapp::VoiceCalls::CaptureDownloadJob.perform_later(call.id, kind)
  end

  def business_initiated?(call_payload)
    call_payload[:direction].to_s.casecmp?('BUSINESS_INITIATED') || find_outbound_call(call_payload).present?
  end

  def find_outbound_call(payload)
    scope = WhatsappVoiceCall.outbound.where(inbox_id: inbox.id)
    call = scope.find_by(provider_call_id: payload[:id]) if payload[:id].present?
    match = payload[:biz_opaque_callback_data].to_s.match(CALLBACK_PATTERN)
    call || (match && scope.find_by(id: match[1]))
  end

  def handle_inbound(call_payload)
    return unless call_payload[:direction].blank? || call_payload[:direction].to_s.casecmp?('USER_INITIATED')

    case call_payload[:event].to_s
    when 'connect' then handle_connect(call_payload)
    when 'terminate' then handle_terminate(call_payload)
    end
  end

  def handle_outbound(call_payload)
    call = find_outbound_call(call_payload)
    return if call.blank?

    case call_payload[:event].to_s
    when 'connect' then handle_outbound_connect(call, call_payload)
    when 'terminate' then handle_terminate(call_payload, call)
    end
  end

  # Meta's SDP answer: the calling agent's browser picks it up through #show.
  def handle_outbound_connect(call, call_payload)
    changed = call.with_lock do
      next false unless call.dialing?

      call.provider_call_id = call_payload[:id] if call_payload[:id].present? && call.provider_call_id.start_with?('pending-')
      call.sdp_answer = call_payload.dig(:session, :sdp)
      call.meta_status = 'CONNECT'
      call.save!
    end
    Whatsapp::VoiceCalls::Notifier.new(call).updated! if changed
  end

  def handle_call_statuses
    call_statuses.each do |status|
      call = find_outbound_call(status)
      next if call.blank?

      changed = call.with_lock { apply_call_status(call, status) }
      Whatsapp::VoiceCalls::Notifier.new(call).updated! if changed
    end
  end

  def apply_call_status(call, status)
    return false unless call.live?

    meta_status = status[:status].to_s.upcase
    call.meta_status = meta_status
    case meta_status
    when 'ACCEPTED'
      call.status = 'in_progress'
      call.answered_at ||= epoch(status[:timestamp]) || Time.zone.now
    when 'REJECTED'
      call.assign_attributes(status: 'rejected', ended_at: epoch(status[:timestamp]) || Time.zone.now, sdp_offer: nil, sdp_answer: nil)
    end
    call.save!
  end

  def processed_params
    @processed_params ||= params.dig(:entry, 0, :changes, 0, :value)
  end

  # The inbox takes calls and the calls module is on (off: the call is not rung).
  def voice_calls_on?
    inbox.channel.try(:receive_voice_calls?) && AccountModules.enabled?(inbox.account, 'whatsapp_calls')
  end

  def handle_connect(call_payload)
    return unless voice_calls_on?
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

  def handle_terminate(call_payload, call = nil)
    call ||= WhatsappVoiceCall.find_by(provider_call_id: call_payload[:id], inbox_id: inbox.id)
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
    clear_sdp(call)
  end

  def clear_sdp(call)
    call.sdp_offer = nil
    call.sdp_answer = nil if call.outbound?
  end

  def apply_error(call, call_payload)
    error = Array(processed_params[:errors]).first || Array(call_payload[:errors]).first
    return if error.blank?

    call.error_code = error[:code] if error[:code].present?
    call.error_message = (error.dig(:error_data, :details).presence || error[:message]).to_s.truncate(250)
  end

  def final_status(call, meta_status)
    return call.status if final_already?(call)
    return 'missed' if call.ringing? || call.answered_at.blank?

    meta_status == 'FAILED' && call.duration_seconds.to_i.zero? ? 'failed' : 'completed'
  end

  # Rejected/missed calls keep their status; an outbound call that failed at dial time too.
  def final_already?(call)
    call.rejected? || call.missed? || (call.outbound? && call.failed?)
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
