# Portions adapted from DeskVoice, Copyright (c) 2026 Rafael Melgaço e contribuidores, MIT License
# (see THIRD_PARTY_NOTICES.md).
#
# The conversation of one call answered by the AI: it relays the audio between the Twilio Media
# Stream and the OpenAI Realtime session and decides when the AI is done. It touches no socket
# and no database: TwilioVoice::Ai::Bridge feeds it the events and gives it two senders.
#
#   session = TwilioVoice::Ai::Session.new(setup: setup, twilio: twilio, openai: openai)
#   session.start(stream_sid)          # configures the Realtime session
#   session.twilio_event(hash)         # every Twilio message (media, mark, stop...)
#   session.openai_event(hash)         # every Realtime server event
#   session.tick                       # timers: time and cost limits, farewell
#   session.closed?                    # the bridge then saves the call and closes the sockets
#   session.outcome                    # 'handoff', 'ended', 'failed' or 'caller_hung_up'
#                                      # (taking a message, TwilioVoice::Ai::Message: never 'handoff')
#
# Both sides speak G.711 u-law at 8 kHz (Twilio's format; Realtime `audio/pcmu`), so the audio
# goes through as it comes, with no resampling.
#
# Interruption, as in DeskVoice: every audio chunk sent to Twilio is
# followed by a `mark`; Twilio echoes the mark when that chunk was played. When the caller starts
# speaking over the AI, the audio still queued at Twilio is dropped (`clear`) and the AI item is cut
# where the caller stopped hearing it (`conversation.item.truncate`), so the model knows what was heard.
#
# Latency of a turn: from the end of the caller's speech that the provider detected
# (`input_audio_buffer.speech_stopped`) to the first audio of the answer.
class TwilioVoice::Ai::Session # rubocop:disable Metrics/ClassLength
  PCMU_BYTES_PER_MS = 8
  # Seconds the farewell may take to be said before the bridge closes anyway.
  FAREWELL_SECONDS = 12
  # Seconds the provider has to confirm the session.
  READY_SECONDS = 10
  # Provider errors after the session started that end the AI part of the call.
  MAX_ERRORS = 5
  OUTCOMES = %w[handoff ended failed caller_hung_up].freeze
  FAREWELLS = {
    'handoff' => 'In one short sentence, tell the caller that you are passing the call to a person of the team now and that ' \
                 'they should stay on the line. Do not ask anything and do not call any tool.',
    'ended' => 'Say a short and friendly goodbye in one sentence. Do not ask anything and do not call any tool.',
    'message' => 'In one short sentence, say goodbye; when the caller left a message, say that the team will get it and ' \
                 'call back. Do not ask anything and do not call any tool.'
  }.freeze

  attr_reader :outcome, :reason, :summary, :error_code, :transcript, :latencies_ms, :greeting_ms, :input_tokens, :output_tokens,
              :cost_cents, :stream_sid

  # The first response: the opening message of the inbox, word for word, or a greeting by the model.
  def self.opening_response(setup)
    greeting = setup.greeting
    return {} unless greeting

    { instructions: "Say exactly the following to the caller, in #{setup.language_name}, without adding anything: \"#{greeting}\"" }
  end

  def initialize(setup:, twilio:, openai:, clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
    @setup = setup
    @twilio = twilio
    @openai = openai
    @clock = clock
    @transcript = []
    @latencies_ms = []
    @input_tokens = 0
    @output_tokens = 0
    @cost_cents = 0.to_d
    @errors = 0
    reset_playback
    @sent_ms = 0
    @transcribed_ms = 0
  end

  def start(stream_sid)
    @stream_sid = stream_sid
    @started_at = now
    @openai.send_json(type: 'session.update', session: session_config)
  end

  def closed?
    @closed == true
  end

  def ready?
    @ready == true
  end

  def seconds
    @started_at ? (now - @started_at).round : 0
  end

  def twilio_event(event)
    return if closed?

    case event['event']
    when 'media' then caller_audio(event['media'].to_h)
    when 'mark' then played(event.dig('mark', 'name'))
    when 'stop' then caller_left
    end
  end

  def openai_event(event) # rubocop:disable Metrics/CyclomaticComplexity
    return if closed?

    case event['type']
    when 'session.updated' then session_ready
    when 'response.created' then @response_active = true
    when 'response.output_audio.delta', 'response.audio.delta' then ai_audio(event)
    when 'response.output_audio_transcript.done', 'response.audio_transcript.done' then said('ai', event['transcript'])
    when 'conversation.item.input_audio_transcription.completed' then caller_said(event)
    when 'input_audio_buffer.speech_started' then interrupt
    when 'input_audio_buffer.speech_stopped' then @turn_ended_at = now
    when 'response.function_call_arguments.done' then tool_call(event)
    when 'response.done' then response_done(event['response'].to_h)
    when 'error' then provider_error(event['error'].to_h)
    end
  end

  def tick
    return if closed?
    return fail!('session_timeout') if !ready? && @started_at && now - @started_at > READY_SECONDS
    return farewell_tick if @wrapping

    limits_tick
  end

  # The provider socket closed by itself.
  def provider_closed
    fail!('provider_closed') unless closed?
  end

  # The bridge stopped for a reason of its own (an exception, the server shutting down).
  def abort!(code)
    fail!(code) unless closed?
  end

  private

  def now
    @clock.call
  end

  def session_config
    {
      type: 'realtime', instructions: @setup.instructions, output_modalities: ['audio'], tools: @setup.tools,
      audio: {
        input: { format: { type: 'audio/pcmu' },
                 transcription: { model: TwilioVoice::Ai::Pricing::TRANSCRIBE_MODEL, language: @setup.transcription_language },
                 turn_detection: { type: 'server_vad', create_response: true, interrupt_response: true } },
        output: { format: { type: 'audio/pcmu' }, voice: @setup.voice }
      }
    }
  end

  def session_ready
    return if ready?

    @ready = true
    request_response(self.class.opening_response(@setup))
  end

  def request_response(response)
    @response_active = true
    @openai.send_json(type: 'response.create', response: response)
  end

  # While the AI says goodbye the caller's audio is not sent: it would cut the farewell.
  def caller_audio(media)
    return if @wrapping || media['payload'].blank?
    return if media['track'].present? && media['track'] != 'inbound'

    @sent_ms += media['payload'].length * 3 / 4 / PCMU_BYTES_PER_MS
    @openai.send_json(type: 'input_audio_buffer.append', audio: media['payload'])
  end

  def ai_audio(event)
    payload = event['delta'].to_s
    return if payload.empty?

    measure_latency
    millis = Base64.decode64(payload).bytesize.to_f / PCMU_BYTES_PER_MS
    track_item(event['item_id'], millis)
    @emitted_ms += millis
    @mark_seq += 1
    name = "ai#{@mark_seq}"
    @marks[name] = @emitted_ms
    @twilio.send_json(event: 'media', streamSid: @stream_sid, media: { payload: payload })
    @twilio.send_json(event: 'mark', streamSid: @stream_sid, mark: { name: name })
  end

  def measure_latency
    if @greeting_ms.nil?
      @greeting_ms = ((now - @started_at) * 1000).round
    elsif @turn_ended_at
      @latencies_ms << ((now - @turn_ended_at) * 1000).round
    end
    @turn_ended_at = nil
  end

  def track_item(item_id, millis)
    return if item_id.blank?

    last = @items.last
    if last && last[:id] == item_id
      last[:emitted_ms] += millis
    else
      @items << { id: item_id, start_ms: @emitted_ms, emitted_ms: millis }
    end
  end

  def played(name)
    ms = @marks.delete(name.to_s)
    @played_ms = ms if ms
  end

  # The caller speaks over the AI: drop what Twilio did not play yet and cut the item there.
  def interrupt
    @turn_ended_at = nil
    return if @wrapping || @emitted_ms <= @played_ms

    @twilio.send_json(event: 'clear', streamSid: @stream_sid)
    cut = @items.find { |item| @played_ms < item[:start_ms] + item[:emitted_ms] }
    if cut
      heard = (@played_ms - cut[:start_ms]).clamp(0, cut[:emitted_ms]).floor
      @openai.send_json(type: 'conversation.item.truncate', item_id: cut[:id], content_index: 0, audio_end_ms: heard)
    end
    reset_playback(keep_seq: true)
  end

  def reset_playback(keep_seq: false)
    @emitted_ms = 0.0
    @played_ms = 0.0
    @items = []
    @marks = {}
    @mark_seq = 0 unless keep_seq
  end

  def said(speaker, text)
    text = text.to_s.strip
    @transcript << [speaker, text] if text.present?
  end

  def caller_said(event)
    said('caller', event['transcript'])
    seconds = [@sent_ms - @transcribed_ms, 0].max / 1000.0
    @transcribed_ms = @sent_ms
    @cost_cents += TwilioVoice::Ai::Pricing.transcription(event['usage'], seconds)
  end

  def tool_call(event)
    arguments = parse(event['arguments'])
    output = { status: 'ok' }
    case event['name']
    when TwilioVoice::Ai::Setup::HANDOFF_TOOL
      reason = TwilioVoice::Ai::Setup::HANDOFF_REASONS.include?(arguments['reason']) ? arguments['reason'] : 'needs_person'
      plan('handoff', reason, arguments['summary'])
      output = { status: 'transferring' }
    when TwilioVoice::Ai::Setup::END_TOOL
      plan('ended', 'caller_done', arguments['summary'])
      output = { status: 'ending' }
    else
      output = { status: 'error', error: 'unknown tool' }
    end
    @openai.send_json(type: 'conversation.item.create', item: { type: 'function_call_output', call_id: event['call_id'], output: output.to_json })
  end

  def parse(json)
    value = JSON.parse(json.to_s)
    value.is_a?(Hash) ? value : {}
  rescue JSON::ParserError
    {}
  end

  # A tool asked to end the AI part: the farewell is asked when the current response ends.
  def plan(outcome, reason, summary)
    return if @wrapping || @planned

    @planned = [outcome, reason, summary.to_s.strip.first(1000).presence]
  end

  def response_done(response)
    @response_active = false
    add_usage(response['usage'])
    if @farewell_asked
      @farewell_said = true
    elsif @planned
      wrap_up(*@planned)
    end
  end

  def add_usage(usage)
    return if usage.blank?

    input, output, cents = TwilioVoice::Ai::Pricing.response(@setup.model, usage)
    @input_tokens += input
    @output_tokens += output
    @cost_cents += cents
  end

  # Ends the AI part: the AI says the farewell, then the bridge closes (TwilioVoice::Ai::Done decides what Twilio does next).
  def wrap_up(outcome, reason, summary = nil)
    return if @wrapping

    @wrapping = true
    @outcome = outcome
    @reason = reason
    @summary = summary
    @wrapping_at = now
    return if @response_active # a response still running: farewell_tick asks the farewell after it

    ask_farewell
  end

  def ask_farewell
    @farewell_asked = true
    @openai.send_json(type: 'conversation.item.create',
                      item: { type: 'message', role: 'system', content: [{ type: 'input_text', text: farewell_text }] })
    request_response({})
  end

  def farewell_text
    FAREWELLS.fetch(@setup.message? && @outcome == 'ended' ? 'message' : @outcome)
  end

  # Taking a message (TwilioVoice::Ai::Message) the call was already passed on: a limit ends it.
  def limit_outcome
    @setup.message? ? 'ended' : 'handoff'
  end

  def limits_tick
    if seconds >= @setup.max_seconds
      wrap_up(limit_outcome, 'time_limit')
    elsif @cost_cents >= @setup.max_cost_cents
      wrap_up(limit_outcome, 'cost_limit')
    end
  end

  def farewell_tick
    return close! if now - @wrapping_at > FAREWELL_SECONDS
    return ask_farewell if !@farewell_asked && !@response_active

    close! if @farewell_said && @played_ms >= @emitted_ms
  end

  def caller_left
    @outcome = 'caller_hung_up' unless @wrapping && @farewell_said
    close!
  end

  def provider_error(error)
    Rails.logger.warn("[TWILIO_VOICE_AI] provider error code=#{error['code']} type=#{error['type']}")
    return fail!('provider_error') unless ready?

    @errors += 1
    # A refused response.create (another one was running) must not leave the farewell waiting.
    @response_active = false if error['code'].to_s.include?('response')
    wrap_up(limit_outcome, 'ai_unavailable') if @errors >= MAX_ERRORS
  end

  def fail!(code)
    @outcome = 'failed'
    @reason = 'ai_unavailable'
    @error_code = code
    close!
  end

  def close!
    @closed = true
  end
end
