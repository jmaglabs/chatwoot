# Twilio callbacks of a call, already matched to the TwilioVoiceCall and signature-checked.
#
#   updater = TwilioVoice::StatusUpdate.new(call, params)
#   updater.call_status   # Status Callback (customer leg): ringing, answered, completed, busy...
#   updater.dial_complete # <Dial action> of an outbound call (DialCallStatus)
#   updater.conference    # conference events of a received call (agent joined, conference ended)
#   updater.recording     # recording ready (RecordingSid): our copy is made by TwilioVoice::RecordingDownloadJob
#
# Callbacks can arrive late, twice or out of order: the first final status wins
# (TwilioVoiceCall#finish!), later ones only fill missing data.
# A transfer (TwilioVoice::Transfer) moves the customer to a new conference: the end of the old conference,
# or of the browser leg that had dialed the customer, is not the end of the call.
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
    return if old_browser_leg?

    status = @params['CallStatus'].to_s
    return finish(status, @params['CallDuration']) if FINAL_STATUSES.key?(status)
    return unless @call.outbound?

    remember_customer_leg
    answered! if status == 'in-progress'
  end

  def dial_complete
    status = @params['DialCallStatus'].to_s
    return if @call.customer_in_conference? || !FINAL_STATUSES.key?(status)

    @call.update!(customer_call_sid: @params['DialCallSid']) if @call.customer_call_sid.blank? && @params['DialCallSid'].present?
    finish(status, @params['DialCallDuration'])
  end

  def conference
    return if old_conference?

    case @params['StatusCallbackEvent'].to_s
    when 'participant-join'
      agent_joined if @params['CallSid'].present? && @params['CallSid'] != @call.customer_call_sid
    when 'conference-end'
      # The AI (TwilioVoice::Ai::Message) or the voicemail of the menu took the customer out of the waiting conference.
      finish('completed', nil) unless moved_out_of_conference?
    end
  end

  def recording
    return unless @params['RecordingStatus'].to_s == 'completed' && RECORDING_SID.match?(@params['RecordingSid'].to_s)

    notify if add_recording!
    keep_recording(@params['RecordingSid'])
  end

  private

  def old_conference?
    @params['FriendlyName'].present? && @params['FriendlyName'] != @call.conference_name
  end

  def taking_message?
    @call.agent_id.nil? && @call.details.dig('ai', 'mode') == TwilioVoice::Ai::Setup::MESSAGE_MODE
  end

  def moved_out_of_conference?
    taking_message? || (@call.agent_id.nil? && @call.details.dig('menu', 'state') == 'voicemail')
  end

  def old_browser_leg?
    @call.outbound? && @call.customer_in_conference? && @params['CallSid'] == @call.provider_call_id
  end

  # Locked: the recording of the first agent arrives while the next one may be joining (both write `details`).
  def add_recording!
    @call.with_lock do
      sids = @call.recording_sids
      next false if sids.include?(@params['RecordingSid'])

      total = @call.recording_duration.to_i + @params['RecordingDuration'].to_i
      @call.update!(recording_sid: sids.first || @params['RecordingSid'], recording_duration: total,
                    details: @call.details.merge('recording_sids' => sids + [@params['RecordingSid']]))
    end
  end

  # Also on a repeated callback: the first one may have ended before the copy was queued.
  def keep_recording(sid)
    TwilioVoice::RecordingDownloadJob.perform_later(@call.id, sid) if @call.recording_wanted?(sid)
  end

  def remember_customer_leg
    attrs = { twilio_status: @params['CallStatus'] }
    attrs[:customer_call_sid] = @params['CallSid'] if @call.customer_call_sid.blank? && @params['CallSid'].present?
    @call.update!(attrs)
  end

  def agent_joined
    @call.with_lock { @call.update!(details: @call.details.merge('conference_sid' => @params['ConferenceSid'])) } if @params['ConferenceSid'].present?
    return answered! if @call.transfer.blank?

    notify if TwilioVoice::Transfer.new(@call).joined!(@params['CallSid'])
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
  # Inbound answered by the AI and not passed to the agents: answered when the AI picked up.
  def backfill_answer(seconds)
    return if @call.answered_at.present?
    return @call.update!(answered_at: seconds.seconds.ago) if @call.outbound? && seconds.to_i.positive?

    ai = @call.details['ai'].to_h
    @call.update!(answered_at: Time.zone.at(ai['started_at'].to_i)) if @call.inbound? && ai['started_at'].present? && ai['handed_off_at'].blank?
  end

  def notify
    TwilioVoice::Notifier.new(@call.reload).updated!
  end
end
