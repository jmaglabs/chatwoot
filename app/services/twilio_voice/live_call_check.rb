# Is an outbound call that blocks a new one really still going on?
#
#   TwilioVoice::LiveCallCheck.new(call).still_live? # true: keep blocking; false: the call was closed here
#
# A call can stay `dialing` or `in_progress` here after it ended: the browser lost it before it reached
# Twilio (page reload, network error) or a final callback did not arrive. Before blocking the agent on it:
# - never reached Twilio (pending- id) for longer than PENDING_GRACE: closed as failed;
# - reached Twilio: its real status is fetched (at most once per FETCH_EVERY) and a final one closes it.
# Any doubt (Twilio error, timeout, call still up there) keeps blocking: a real call is never dropped.
class TwilioVoice::LiveCallCheck
  PENDING_GRACE = 30.seconds
  FETCH_EVERY = 15.seconds
  FETCH_TIMEOUT = 5

  def initialize(call)
    @call = call
  end

  def still_live?
    return false unless @call.live?
    return still_connecting? if @call.main_call_sid.blank?
    return true unless fetch_due?

    status = twilio_status
    return true unless TwilioVoice::StatusUpdate::FINAL_STATUSES.key?(status)

    close(TwilioVoice::StatusUpdate::FINAL_STATUSES[status], status)
  end

  private

  def still_connecting?
    return true if @call.created_at > PENDING_GRACE.ago

    close('failed', nil)
  end

  def fetch_due?
    Rails.cache.write("twilio_voice:live_call_check:#{@call.id}", true, expires_in: FETCH_EVERY, unless_exist: true)
  end

  def twilio_status
    @call.channel.rest_client(timeout: FETCH_TIMEOUT).calls(@call.main_call_sid).fetch.status.to_s
  rescue StandardError => e
    Rails.logger.warn("[TwilioVoice::LiveCallCheck] call #{@call.id}: #{e.class}")
    nil
  end

  def close(status, twilio_status)
    TwilioVoice::Notifier.new(@call).updated! if @call.finish!(status: status, twilio_status: twilio_status)
    false
  end
end
