# Idea from DeskVoice (MIT, see THIRD_PARTY_NOTICES.md): a transfer nobody answers goes back to the AI.
#
# The AI passed a call to the team (TwilioVoice::Ai::Done) and nobody picked it up in ring_seconds: instead of
# the "nobody can answer" message, the AI takes the call back to take a message (name, what they need, the best
# time and number to call back). TwilioVoice::RingTimeoutJob asks it before giving up on the call.
#
#   TwilioVoice::Ai::Message.new(call).start!   # true when the AI took the call back
#
# Once per call, and only when the inbox keeps "a IA anota um recado" on and the AI can still answer
# (TwilioVoice::Ai::Setup in mode 'message'). The customer leg gets the AI stream again by a REST update;
# the result of the first part of the call stays in details['ai']['first']. The call ends as missed, with
# the message in a private note of the conversation (TwilioVoice::Ai::Finisher), so the team calls back.
class TwilioVoice::Ai::Message
  FIRST_KEYS = %w[outcome reason summary seconds cost_cents model greeting_ms turns latency_ms_avg latency_ms_max].freeze

  def initialize(call)
    @call = call
  end

  def start!
    return false unless eligible?

    setup = TwilioVoice::Ai::Setup.new(channel: @call.channel, conversation: @call.conversation, mode: TwilioVoice::Ai::Setup::MESSAGE_MODE)
    unless setup.ready?
      Rails.logger.info("[TWILIO_VOICE_AI] no message call_id=#{@call.id} code=#{setup.problem}")
      return false
    end
    return false unless take_back!(setup)

    redirect!
  end

  private

  def ai
    @call.details['ai'].to_h
  end

  def eligible?
    passed_on_by_ai? && @call.status == 'ringing' && @call.agent_id.nil? && @call.main_call_sid.present? && inbox_wants_it?
  end

  # Passed on by the AI, and not already taking a message.
  def passed_on_by_ai?
    @call.inbound? && ai['handed_off_at'].present? && ai['mode'] != TwilioVoice::Ai::Setup::MESSAGE_MODE
  end

  def inbox_wants_it?
    settings = @call.channel.ai_voice
    settings.enabled? && settings.take_message?
  end

  # Locked: an agent may accept the call at the same moment.
  def take_back!(setup)
    @call.with_lock do
      next false unless @call.status == 'ringing' && @call.agent_id.nil?

      @call.update!(status: 'in_progress', details: @call.details.merge('ai' => message_details(setup)))
      true
    end
  end

  def message_details(setup)
    { 'state' => 'answering', 'mode' => TwilioVoice::Ai::Setup::MESSAGE_MODE, 'agent_id' => setup.agent.id,
      'agent_name' => setup.agent.name, 'started_at' => ai['started_at'], 'handed_off_at' => ai['handed_off_at'],
      'message_started_at' => Time.current.to_i, 'first' => ai.slice(*FIRST_KEYS) }
  end

  def redirect!
    twiml = TwilioVoice::Twiml.ai_stream(@call, TwilioVoice::Ai::StreamToken.issue(@call))
    @call.channel.rest_client.calls(@call.main_call_sid).update(twiml: twiml)
    TwilioVoice::Notifier.new(@call).updated!
    true
  rescue Twilio::REST::TwilioError => e
    # The call stays in_progress: RingTimeoutJob ends it as missed with the usual message.
    Rails.logger.warn("[TWILIO_VOICE_AI] message redirect failed call_id=#{@call.id}: #{e.message}")
    false
  end
end
