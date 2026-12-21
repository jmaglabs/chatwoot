require 'rails_helper'

# No socket and no provider: both sides are fakes that keep what the session sends.
RSpec.describe TwilioVoice::Ai::Session do
  let(:sender) do
    Class.new do
      attr_reader :sent

      def initialize
        @sent = []
      end

      def send_json(payload)
        @sent << payload.deep_stringify_keys
      end

      def types
        @sent.map { |item| item['type'] || item['event'] }
      end
    end
  end
  let(:twilio) { sender.new }
  let(:openai) { sender.new }
  let(:clock_time) { [100.0] }
  let(:setup) do
    instance_double(TwilioVoice::Ai::Setup, instructions: 'Você é a Sofia.', tools: [{ type: 'function', name: 'end_call' }],
                                            voice: 'marin', model: 'gpt-realtime-2.1-mini', greeting: 'Olá, aqui é a Sofia.',
                                            language_name: 'Brazilian Portuguese', transcription_language: 'pt',
                                            max_seconds: 300, max_cost_cents: 50, message?: false)
  end
  let(:session) { described_class.new(setup: setup, twilio: twilio, openai: openai, clock: -> { clock_time.first }) }

  def advance(seconds)
    clock_time[0] += seconds
  end

  # 20 ms of u-law audio (160 bytes).
  def audio(bytes = 160)
    Base64.strict_encode64("\xFF".b * bytes)
  end

  def ready_session
    session.start('MZ1')
    session.openai_event('type' => 'session.updated')
    openai.sent.clear
    session
  end

  def ai_says(item_id, bytes = 160)
    session.openai_event('type' => 'response.output_audio.delta', 'item_id' => item_id, 'delta' => audio(bytes))
  end

  it 'configures the Realtime session for phone audio, in pt-BR, with the agent instructions and tools' do
    session.start('MZ1')

    update = openai.sent.first
    expect(update['type']).to eq('session.update')
    expect(update['session']).to include('type' => 'realtime', 'instructions' => 'Você é a Sofia.', 'output_modalities' => ['audio'],
                                         'tools' => [{ 'type' => 'function', 'name' => 'end_call' }])
    expect(update.dig('session', 'audio', 'input', 'format')).to eq('type' => 'audio/pcmu')
    expect(update.dig('session', 'audio', 'output')).to eq('format' => { 'type' => 'audio/pcmu' }, 'voice' => 'marin')
    expect(update.dig('session', 'audio', 'input', 'transcription')).to eq('model' => 'gpt-4o-mini-transcribe', 'language' => 'pt')
    expect(update.dig('session', 'audio', 'input', 'turn_detection')).to include('type' => 'server_vad', 'interrupt_response' => true)
  end

  it 'says the opening message once the session is ready' do
    session.start('MZ1')
    2.times { session.openai_event('type' => 'session.updated') }

    expect(openai.types).to eq(%w[session.update response.create])
    expect(openai.sent.last.dig('response', 'instructions')).to include('"Olá, aqui é a Sofia."', 'Brazilian Portuguese')
    expect(session).to be_ready
  end

  it 'lets the model greet when there is no opening message' do
    allow(setup).to receive(:greeting).and_return(nil)
    ready = described_class.new(setup: setup, twilio: twilio, openai: openai)
    ready.start('MZ1')
    ready.openai_event('type' => 'session.updated')

    expect(openai.sent.last).to eq('type' => 'response.create', 'response' => {})
  end

  it 'passes the caller audio through as it comes and ignores other tracks' do
    ready_session
    session.twilio_event('event' => 'media', 'media' => { 'track' => 'inbound', 'payload' => audio })
    session.twilio_event('event' => 'media', 'media' => { 'track' => 'outbound', 'payload' => audio })

    expect(openai.sent).to eq([{ 'type' => 'input_audio_buffer.append', 'audio' => audio }])
  end

  it 'plays the AI audio at Twilio, each chunk followed by a mark' do
    ready_session
    ai_says('item_1')
    ai_says('item_1')

    expect(twilio.sent).to eq([
                                { 'event' => 'media', 'streamSid' => 'MZ1', 'media' => { 'payload' => audio } },
                                { 'event' => 'mark', 'streamSid' => 'MZ1', 'mark' => { 'name' => 'ai1' } },
                                { 'event' => 'media', 'streamSid' => 'MZ1', 'media' => { 'payload' => audio } },
                                { 'event' => 'mark', 'streamSid' => 'MZ1', 'mark' => { 'name' => 'ai2' } }
                              ])
  end

  it 'cuts the AI where the caller stopped hearing it when the caller speaks over it' do
    ready_session
    3.times { ai_says('item_1') } # 60 ms sent
    session.twilio_event('event' => 'mark', 'mark' => { 'name' => 'ai1' }) # 20 ms played
    twilio.sent.clear

    session.openai_event('type' => 'input_audio_buffer.speech_started')

    expect(twilio.sent).to eq([{ 'event' => 'clear', 'streamSid' => 'MZ1' }])
    expect(openai.sent).to eq([{ 'type' => 'conversation.item.truncate', 'item_id' => 'item_1', 'content_index' => 0,
                                 'audio_end_ms' => 20 }])
  end

  it 'does not cut anything when the AI audio was all played' do
    ready_session
    ai_says('item_1')
    session.twilio_event('event' => 'mark', 'mark' => { 'name' => 'ai1' })
    twilio.sent.clear

    session.openai_event('type' => 'input_audio_buffer.speech_started')

    expect(twilio.sent).to be_empty
    expect(openai.sent).to be_empty
  end

  it 'measures the greeting and the answer latency' do
    ready_session
    advance(0.8)
    ai_says('item_1')
    session.openai_event('type' => 'input_audio_buffer.speech_stopped')
    advance(0.6)
    ai_says('item_2')
    ai_says('item_2')

    expect(session.greeting_ms).to eq(800)
    expect(session.latencies_ms).to eq([600])
  end

  it 'keeps the transcript of both sides' do
    ready_session
    session.openai_event('type' => 'response.output_audio_transcript.done', 'transcript' => 'Olá, aqui é a Sofia.')
    session.openai_event('type' => 'conversation.item.input_audio_transcription.completed', 'transcript' => ' Qual o horário? ')

    expect(session.transcript).to eq([['ai', 'Olá, aqui é a Sofia.'], ['caller', 'Qual o horário?']])
  end

  it 'adds the cost of each response and transcription' do
    ready_session
    session.openai_event('type' => 'response.done', 'response' => {
                           'usage' => { 'input_tokens' => 1000, 'output_tokens' => 500,
                                        'input_token_details' => { 'audio_tokens' => 1000, 'text_tokens' => 0, 'cached_tokens' => 0 },
                                        'output_token_details' => { 'audio_tokens' => 500, 'text_tokens' => 0 } }
                         })
    session.openai_event('type' => 'conversation.item.input_audio_transcription.completed', 'transcript' => 'Oi',
                         'usage' => { 'type' => 'duration', 'seconds' => 60 })

    # 1000 × 10 + 500 × 20 = 20000 USD/1M → 2 cents; one minute of transcription → 0.3 cent
    expect(session.cost_cents).to eq(BigDecimal('2.3'))
    expect([session.input_tokens, session.output_tokens]).to eq([1000, 500])
  end

  describe 'tools' do
    def call_tool(name, arguments)
      session.openai_event('type' => 'response.created')
      session.openai_event('type' => 'response.function_call_arguments.done', 'call_id' => 'call_1', 'name' => name,
                           'arguments' => arguments.to_json)
    end

    it 'says goodbye after the handoff tool and then closes when the goodbye was heard' do
      ready_session
      call_tool('transfer_to_human', reason: 'customer_asked', summary: 'Quer falar do pedido 12.')

      expect(openai.sent.first).to include('type' => 'conversation.item.create')
      expect(openai.sent.first['item']).to include('type' => 'function_call_output', 'call_id' => 'call_1')

      session.openai_event('type' => 'response.done', 'response' => {})
      expect(openai.types.last(2)).to eq(%w[conversation.item.create response.create])
      expect(openai.sent[-2].dig('item', 'role')).to eq('system')

      ai_says('item_bye')
      session.openai_event('type' => 'response.done', 'response' => {})
      session.tick
      expect(session).not_to be_closed

      session.twilio_event('event' => 'mark', 'mark' => { 'name' => 'ai1' })
      session.tick
      expect(session).to be_closed
      expect([session.outcome, session.reason, session.summary]).to eq(['handoff', 'customer_asked', 'Quer falar do pedido 12.'])
    end

    it 'ends the call with end_call' do
      ready_session
      call_tool('end_call', summary: 'Tirou dúvida do horário.')
      session.openai_event('type' => 'response.done', 'response' => {})
      session.openai_event('type' => 'response.done', 'response' => {})
      session.tick

      expect(session).to be_closed
      expect([session.outcome, session.summary]).to eq(['ended', 'Tirou dúvida do horário.'])
    end

    it 'treats an unknown handoff reason as needs_person' do
      ready_session
      call_tool('transfer_to_human', reason: 'whatever', summary: '')
      session.openai_event('type' => 'response.done', 'response' => {})

      expect([session.outcome, session.reason, session.summary]).to eq(['handoff', 'needs_person', nil])
    end

    it 'closes anyway when the goodbye takes too long' do
      ready_session
      call_tool('end_call', summary: 'x')
      session.openai_event('type' => 'response.done', 'response' => {})
      advance(described_class::FAREWELL_SECONDS + 1)
      session.tick

      expect(session).to be_closed
      expect(session.outcome).to eq('ended')
    end
  end

  describe 'limits' do
    it 'passes the call to the team when the time is over' do
      ready_session
      session.openai_event('type' => 'response.done', 'response' => {}) # the greeting
      advance(300)
      session.tick

      expect(session.outcome).to eq('handoff')
      expect(session.reason).to eq('time_limit')
      expect(openai.types).to eq(%w[conversation.item.create response.create])
    end

    it 'passes the call to the team when the cost is over' do
      allow(setup).to receive(:max_cost_cents).and_return(1)
      ready_session
      session.openai_event('type' => 'response.done', 'response' => {
                             'usage' => { 'input_tokens' => 0, 'output_tokens' => 1000 }
                           })
      session.tick

      expect([session.outcome, session.reason]).to eq(%w[handoff cost_limit])
    end

    it 'ends a call that was taking a message when the time is over, since it was already passed on' do
      allow(setup).to receive(:message?).and_return(true)
      ready_session
      session.openai_event('type' => 'response.done', 'response' => {}) # the greeting
      advance(300)
      session.tick

      expect([session.outcome, session.reason]).to eq(%w[ended time_limit])
      expect(openai.sent.first.dig('item', 'content', 0, 'text')).to include('the team will get it')
    end

    it 'asks for the goodbye only after the response that was running' do
      ready_session
      session.openai_event('type' => 'response.created')
      advance(300)
      session.tick
      expect(openai.sent).to be_empty

      session.openai_event('type' => 'response.done', 'response' => {})
      session.tick
      expect(openai.types).to eq(%w[conversation.item.create response.create])
    end
  end

  describe 'failures' do
    it 'fails when the provider never confirms the session' do
      session.start('MZ1')
      advance(described_class::READY_SECONDS + 1)
      session.tick

      expect(session).to be_closed
      expect([session.outcome, session.error_code]).to eq(%w[failed session_timeout])
    end

    it 'fails at once on an error before the session is ready' do
      session.start('MZ1')
      session.openai_event('type' => 'error', 'error' => { 'code' => 'invalid_api_key' })

      expect([session.outcome, session.error_code]).to eq(%w[failed provider_error])
    end

    it 'fails when the provider socket closes' do
      ready_session
      session.provider_closed

      expect([session.outcome, session.error_code]).to eq(%w[failed provider_closed])
    end

    it 'passes the call on after repeated errors during the call' do
      ready_session
      described_class::MAX_ERRORS.times { session.openai_event('type' => 'error', 'error' => { 'code' => 'x' }) }

      expect([session.outcome, session.reason]).to eq(%w[handoff ai_unavailable])
    end
  end

  it 'records a caller who hung up' do
    ready_session
    session.twilio_event('event' => 'stop')

    expect(session).to be_closed
    expect(session.outcome).to eq('caller_hung_up')
  end
end
