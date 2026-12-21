# Relays one call answered by the AI, in a thread of its own (TwilioVoice::Ai::StreamEndpoint):
#   1. waits for the `start` of the Twilio Media Stream and checks its token (TwilioVoice::Ai::StreamToken);
#   2. opens the OpenAI Realtime session with the account's key (TwilioVoice::Ai::RealtimeSocket);
#      and, when the inbox records calls, asks for the recording of the AI part (TwilioVoice::AiRecordingJob);
#   3. moves the events between both sockets (TwilioVoice::Ai::Session) until the AI is done;
#   4. saves the result in the call (TwilioVoice::Ai::Finisher) BEFORE closing the Twilio socket: closing it
#      makes Twilio ask the <Connect action> (TwilioVoice::Ai::Done), which reads that result.
# The database is used only in steps 1 and 4, each in its own executor block, so no connection is held
# while the call lasts.
class TwilioVoice::Ai::Bridge
  START_SECONDS = 5
  SELECT_SECONDS = 0.2

  def initialize(channel_id:, twilio:, clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
    @channel_id = channel_id
    @twilio = twilio
    @clock = clock
  end

  def run
    start_event = wait_for_start
    return if start_event.nil?

    prepared = with_database { prepare(start_event) }
    return if prepared.nil?

    relay
    with_database { TwilioVoice::Ai::Finisher.new(call: @call, setup: @setup, session: @session).perform }
  rescue StandardError => e
    finish_after_error(e)
  ensure
    @openai&.close
    @twilio.close
  end

  private

  def now
    @clock.call
  end

  def with_database(&)
    Rails.application.executor.wrap { ActiveRecord::Base.connection_pool.with_connection(&) }
  end

  def wait_for_start
    started = nil
    @twilio.on_json { |event| started ||= event if event['event'] == 'start' }
    deadline = now + START_SECONDS
    until started || now >= deadline
      next unless @twilio.io.wait_readable(SELECT_SECONDS)
      return unless @twilio.receive
    end
    started
  end

  def prepare(event)
    start = event['start'].to_h
    @call = find_call(start)
    return refuse('invalid_token') if @call.nil?

    @setup = TwilioVoice::Ai::Setup.new(channel: @call.channel, conversation: @call.conversation, mode: @call.details.dig('ai', 'mode'))
    return refuse(@setup.problem) unless @setup.ready?

    open_session(start['streamSid'] || event['streamSid'])
  end

  def find_call(start)
    call_id = TwilioVoice::Ai::StreamToken.call_id(start.dig('customParameters', 'token'), start['callSid'])
    call = TwilioVoiceCall.find_by(id: call_id) if call_id
    call if call&.inbox&.channel_id == @channel_id && call.in_progress? && call.details.dig('ai', 'state') == 'answering'
  end

  # No AI for this stream: closing it makes Twilio ask the <Connect action>, which rings the agents.
  def refuse(code)
    Rails.logger.info("[TWILIO_VOICE_AI] stream refused channel_id=#{@channel_id} call_id=#{@call&.id} code=#{code}")
    TwilioVoice::Ai::Finisher.refused(@call, code) if @call
    nil
  end

  def open_session(stream_sid)
    @openai = TwilioVoice::Ai::RealtimeSocket.open(api_key: @setup.api_key, model: @setup.model)
    @session = TwilioVoice::Ai::Session.new(setup: @setup, twilio: @twilio, openai: @openai, clock: @clock)
    @twilio.on_json { |payload| @session.twilio_event(payload) }
    @openai.on_json { |payload| @session.openai_event(payload) }
    # Reads the instructions (knowledge base, memory) now, while the database is at hand.
    @session.start(stream_sid)
    TwilioVoice::AiRecordingJob.perform_later(@call.id, 'start') if @call.channel.recording_enabled?
    true
  rescue TwilioVoice::Ai::RealtimeSocket::Error => e
    Rails.logger.warn("[TWILIO_VOICE_AI] provider unreachable call_id=#{@call.id}: #{e.message}")
    TwilioVoice::Ai::Finisher.refused(@call, 'provider_unreachable')
    nil
  end

  def relay
    until @session.closed?
      readable, = IO.select([@twilio.io, @openai.io], nil, nil, SELECT_SECONDS)
      Array(readable).each { |io| read(io) }
      @session.tick
    end
  end

  def read(io)
    if io == @twilio.io
      @session.twilio_event('event' => 'stop') unless @twilio.receive
    else
      @session.provider_closed unless @openai.receive
    end
  end

  # The error message and the first lines of the backtrace only: never the payloads of the call.
  def finish_after_error(error)
    Rails.logger.error("[TWILIO_VOICE_AI] bridge error call_id=#{@call&.id}: #{error.class}: #{error.message} " \
                       "at #{Array(error.backtrace).first(3).join(' | ')}")
    return if @call.nil? || @setup.nil? || @session.nil?

    @session.abort!('bridge_error')
    with_database { TwilioVoice::Ai::Finisher.new(call: @call, setup: @setup, session: @session).perform }
  rescue StandardError => e
    Rails.logger.error("[TWILIO_VOICE_AI] finisher error call_id=#{@call&.id}: #{e.class}")
  end
end
