# <Connect action> of a call the AI answered: Twilio asks it when the Media Stream ends, with the caller still
# on the line. The result saved by TwilioVoice::Ai::Finisher decides what comes next:
#   ended            the AI finished the call (end_call): hang up; the call counts as answered by the AI
#   caller_hung_up   nothing to do: hang up
#   handoff/failed   or no result at all (the stream never started, the server restarted): the call rings the
#                    inbox agents like any received call, and the customer waits with hold music
# Taking a message after a transfer nobody answered (TwilioVoice::Ai::Message): the call was already passed on, so
# it hangs up after the message, or plays the "nobody can answer" message when the AI could not take it.
#
#   twiml = TwilioVoice::Ai::Done.new(call).perform
class TwilioVoice::Ai::Done
  def initialize(call)
    @call = call
  end

  def perform
    return TwilioVoice::Twiml.hangup unless @call.live?
    return message_done if taking_message?
    return TwilioVoice::Twiml.customer_waits(@call) unless ai_in_progress?

    case ai['outcome']
    when 'ended' then answered_by_ai
    when 'caller_hung_up' then TwilioVoice::Twiml.hangup
    else ring_agents
    end
  end

  private

  def ai
    @call.details['ai'].to_h
  end

  # Still with the AI: in_progress, no agent and not passed to the agents yet.
  def ai_in_progress?
    @call.in_progress? && @call.agent_id.nil? && ai.present? && ai['handed_off_at'].blank?
  end

  def taking_message?
    @call.in_progress? && @call.agent_id.nil? && ai['mode'] == TwilioVoice::Ai::Setup::MESSAGE_MODE
  end

  def message_done
    return TwilioVoice::Twiml.hangup if %w[ended caller_hung_up].include?(ai['outcome'])

    TwilioVoice::Twiml.unavailable(TwilioVoice::Notifier.new(@call).locale)
  end

  def answered_by_ai
    @call.with_lock { @call.update!(answered_at: ai_started_at) if @call.answered_at.blank? }
    TwilioVoice::Twiml.hangup
  end

  def ai_started_at
    Time.zone.at(ai['started_at'].to_i)
  end

  def ring_agents
    rang = @call.with_lock do
      next false unless ai_in_progress?

      @call.update!(status: 'ringing', details: @call.details.merge('ai' => ai.merge('handed_off_at' => Time.current.to_i)))
    end
    if rang
      TwilioVoice::Notifier.new(@call).ringing!
      TwilioVoice::RingTimeoutJob.set(wait: @call.channel.ring_seconds.seconds).perform_later(@call.id)
      # The conference records the agents' part: the recording of the AI part stops here.
      TwilioVoice::AiRecordingJob.perform_later(@call.id, 'stop') if ai['recording_sid'].present?
    end
    TwilioVoice::Twiml.customer_waits(@call)
  end
end
