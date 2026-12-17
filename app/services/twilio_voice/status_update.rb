# Twilio callbacks of a call, already matched to the TwilioVoiceCall and signature-checked.
#
#   updater = TwilioVoice::StatusUpdate.new(call, params)
#   updater.call_status   # Status Callback (customer leg): ringing, answered, completed, busy...
#   updater.dial_complete # <Dial action> of an outbound call (DialCallStatus)
#   updater.conference    # conference events of a received call (agent joined, conference ended)
#   updater.recording     # recording ready (RecordingSid); the file stays at Twilio
#
# Callbacks can arrive late, twice or out of order: the first final status wins
# (TwilioVoiceCall#finish!), later ones only fill missing data.
class TwilioVoice::StatusUpdate
  FINAL_STATUSES = {
    'completed' => 'completed', 'busy' => 'rejected', 'no-answer' => 'missed', 'canceled' => 'missed', 'failed' => 'failed'
  }.freeze
  RECORDING_SID = /\ARE[0-9a-f]{32}\z/i

  def initialize(call, params)
    @call = call
    @params = params
  end

  def call_status
    status = @params['CallStatus'].to_s
    return finish(status, @params['CallDuration']) if FINAL_STATUSES.key?(status)
    return unless @call.outbound?

    remember_customer_leg
    answered! if status == 'in-progress'
  end

  def dial_complete
    status = @params['DialCallStatus'].to_s
    return unless FINAL_STATUSES.key?(status)

    @call.update!(customer_call_sid: @params['DialCallSid']) if @call.customer_call_sid.blank? && @params['DialCallSid'].present?
    finish(status, @params['DialCallDuration'])
  end

  def conference
    case @params['StatusCallbackEvent'].to_s
    when 'participant-join'
      agent_joined if @params['CallSid'].present? && @params['CallSid'] != @call.customer_call_sid
    when 'conference-end'
      finish('completed', nil)
    end
  end

  def recording
    return unless @params['RecordingStatus'].to_s == 'completed' && RECORDING_SID.match?(@params['RecordingSid'].to_s)

    @call.update!(recording_sid: @params['RecordingSid'], recording_duration: @params['RecordingDuration'].to_i)
    notify
  end

  private

  def remember_customer_leg
    attrs = { twilio_status: @params['CallStatus'] }
    attrs[:customer_call_sid] = @params['CallSid'] if @call.customer_call_sid.blank? && @params['CallSid'].present?
    @call.update!(attrs)
  end

  def agent_joined
    @call.update!(details: @call.details.merge('conference_sid' => @params['ConferenceSid'])) if @params['ConferenceSid'].present?
    answered!
  end

  def answered!
    notify if @call.mark_answered!
  end

  def finish(twilio_status, duration)
    status = FINAL_STATUSES.fetch(twilio_status)
    seconds = duration.presence&.to_i
    backfill_answer(seconds) if status == 'completed'
    status = 'missed' if status == 'completed' && @call.answered_at.blank?
    # Inbound: the customer leg also counts the wait, so talk time comes from answered_at.
    seconds = nil if @call.inbound?
    notify if @call.finish!(status: status, duration: seconds, twilio_status: twilio_status, **error_details)
  end

  def error_details
    { error_code: @params['ErrorCode'].presence&.to_i, error_message: @params['ErrorMessage'].presence }
  end

  # Outbound: a completed customer leg was answered even if the `answered` event got lost.
  def backfill_answer(seconds)
    return unless @call.outbound? && @call.answered_at.blank? && seconds.to_i.positive?

    @call.update!(answered_at: seconds.seconds.ago)
  end

  def notify
    TwilioVoice::Notifier.new(@call.reload).updated!
  end
end
