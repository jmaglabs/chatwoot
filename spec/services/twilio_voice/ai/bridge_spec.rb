require 'rails_helper'
require 'websocket/driver'

# A whole call over real WebSockets on local socket pairs: this spec plays Twilio and the OpenAI Realtime
# server; nothing leaves the machine.
RSpec.describe TwilioVoice::Ai::Bridge do
  include_context 'with Twilio voice encryption'

  let(:account) { create(:account) }
  let(:channel) { create(:channel_twilio_voice, account: account) }
  let(:bot) { create(:agent_bot, account: account) }
  let(:agent) { create(:crm_ai_agent, account: account, name: 'Sofia', agent_bot: bot) }
  let(:conversation) { create(:conversation, account: account, inbox: channel.inbox) }
  let(:call) do
    create(:twilio_voice_call, inbox: channel.inbox, conversation: conversation, contact: conversation.contact, status: 'in_progress',
                               details: { 'ai' => { 'state' => 'answering', 'agent_id' => agent.id, 'started_at' => Time.current.to_i } })
  end
  let(:audio) { Base64.strict_encode64("\xFF".b * 160) }

  # One end of a socket pair seen by websocket-driver.
  let(:peer) do
    Class.new do
      attr_reader :url, :io

      def initialize(io, url = 'ws://localhost/')
        @io = io
        @url = url
      end

      def write(data)
        @io.write(data)
      rescue IOError, SystemCallError
        nil
      end
    end
  end

  before do
    create(:crm_ai_setting, :active, account: account)
    CrmAiAgentInbox.create!(crm_ai_agent: agent, inbox: channel.inbox)
    allow(Crm::Ai::AccountProvider).to receive(:key_for).and_return(instance_double(CrmAiProviderKey, api_key: 'fixture-openai-key',
                                                                                                      api_base_url: nil))
    channel.update!(ai_voice_settings: { greeting: 'Olá!' })
  end

  # Twilio side: the client handshake is read here (Puma reads it in production) and becomes the Rack env.
  def twilio_pair
    bridge_io, twilio_io = UNIXSocket.pair
    handshake = StringIO.new
    client = WebSocket::Driver.client(Struct.new(:url, :out).new('ws://localhost/twilio/voice/x/media_stream', handshake).tap do |socket|
      socket.define_singleton_method(:write) { |data| out.write(data) }
    end)
    client.start
    env = handshake_env(handshake.string)
    server = TwilioVoice::Ai::SocketDriver.server(bridge_io, env)
    server.start
    [server, client, twilio_io]
  end

  def safe_write(io, data)
    io.write(data)
  rescue IOError, SystemCallError
    nil
  end

  # Moves the bytes of each readable socket to its driver until the bridge thread ends.
  def pump(thread, drivers, seconds)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
    open = drivers.keys
    while thread.alive? && open.any? && Process.clock_gettime(Process::CLOCK_MONOTONIC) < deadline
      readable, = IO.select(open, nil, nil, 0.05)
      Array(readable).each { |io| open.delete(io) unless feed(io, drivers.fetch(io)) }
    end
    thread.join(2)
    # A bridge still running would hold the test database connection after the example.
    thread.kill.join(1) if thread.alive?
  end

  # false once the socket is closed.
  def feed(io, driver)
    data = io.read_nonblock(16_384, exception: false)
    return true if data == :wait_readable
    return false if data.nil?

    driver.parse(data)
    true
  rescue IOError, SystemCallError
    false
  end

  def handshake_env(request)
    lines = request.split("\r\n")
    headers = lines.drop(1).take_while(&:present?).to_h { |line| line.split(': ', 2) }
    { 'REQUEST_METHOD' => 'GET', 'PATH_INFO' => '/twilio/voice/x/media_stream', 'rack.url_scheme' => 'http' }
      .merge(headers.transform_keys { |name| "HTTP_#{name.upcase.tr('-', '_')}" })
  end

  # The Twilio client driver was started on a buffer (see #twilio_pair); from now on it writes to the socket.
  def plug(client, io)
    writer = ->(data) { safe_write(io, data) }
    client.instance_variable_get(:@socket).define_singleton_method(:write) { |data| writer.call(data) }
  end

  # One AI turn: audio, its transcript and the end; the turn that answers the caller also calls end_call.
  def ai_turn(openai, number, end_call:)
    openai.text({ type: 'response.created' }.to_json)
    openai.text({ type: 'response.output_audio.delta', item_id: "item_#{number}", delta: audio }.to_json)
    openai.text({ type: 'response.output_audio_transcript.done', transcript: end_call ? 'Abrimos às 9h.' : 'Olá!' }.to_json)
    if end_call
      openai.text({ type: 'response.function_call_arguments.done', call_id: 'c1', name: 'end_call',
                    arguments: { summary: 'Cliente só queria o horário.' }.to_json }.to_json)
    end
    openai.text({ type: 'response.done', response: { usage: { input_tokens: 100, output_tokens: 50 } } }.to_json)
  end

  # The OpenAI Realtime server: greets, answers the caller with end_call and says the farewell.
  def fake_openai(openai, received)
    openai.on(:connect) { openai.start }
    openai.on(:message) do |event|
      received << JSON.parse(event.data)['type']
      turns = received.count('response.create') + received.count('input_audio_buffer.append').clamp(0, 1)
      case received.last
      when 'session.update' then openai.text({ type: 'session.updated' }.to_json)
      # The greeting first; the farewell asked after end_call last.
      when 'response.create' then ai_turn(openai, turns, end_call: false)
      when 'input_audio_buffer.append'
        next unless received.count('input_audio_buffer.append') == 1

        openai.text({ type: 'conversation.item.input_audio_transcription.completed', transcript: 'Que horas abre?' }.to_json)
        ai_turn(openai, turns, end_call: true)
      end
    end
  end

  # Twilio: starts the stream with the call token, acks every mark and answers the greeting once.
  def fake_twilio(client, received, token)
    client.on(:message) do |event|
      payload = JSON.parse(event.data)
      received << payload['event']
      client.text({ event: 'mark', mark: payload['mark'] }.to_json) if payload['event'] == 'mark'
      next if payload['event'] != 'media' || received.count('media') > 1

      client.text({ event: 'media', media: { track: 'inbound', payload: audio } }.to_json)
    end
    client.on(:open) do
      client.text({ event: 'connected' }.to_json)
      client.text({ event: 'start', streamSid: 'MZ1',
                    start: { streamSid: 'MZ1', callSid: call.provider_call_id, customParameters: { token: token } } }.to_json)
    end
  end

  it 'answers with the AI, ends the call with end_call and saves what happened' do
    channel.update!(recording_enabled: true)
    server, twilio_client, twilio_io = twilio_pair
    plug(twilio_client, twilio_io)
    openai_bridge_io, openai_io = UNIXSocket.pair
    openai = WebSocket::Driver.server(peer.new(openai_io))
    allow(TwilioVoice::Ai::RealtimeSocket).to receive(:open)
      .with(api_key: 'fixture-openai-key', model: 'gpt-realtime-2.1-mini')
      .and_return(TwilioVoice::Ai::SocketDriver.client(openai_bridge_io, 'wss://api.openai.com/v1/realtime', {}).tap(&:start))
    openai_got = []
    twilio_got = []
    fake_openai(openai, openai_got)
    fake_twilio(twilio_client, twilio_got, TwilioVoice::Ai::StreamToken.issue(call))

    thread = Thread.new { described_class.new(channel_id: channel.id, twilio: server).run }
    pump(thread, { twilio_io => twilio_client, openai_io => openai }, 20)

    expect([thread.alive?, openai_got & %w[session.update input_audio_buffer.append response.create conversation.item.create],
            twilio_got & %w[media mark]])
      .to eq([false, %w[session.update response.create input_audio_buffer.append conversation.item.create], %w[media mark]])
    expect(call.reload.details['ai']).to include('state' => 'finished', 'outcome' => 'ended', 'summary' => 'Cliente só queria o horário.',
                                                 'model' => 'gpt-realtime-2.1-mini')
    expect(CrmAiUsage.find_by(feature: 'voice_call'))
      .to have_attributes(account_id: account.id, conversation_id: conversation.id, status: 'ok', input_tokens: 300, output_tokens: 150,
                          source_type: 'CrmAiAgent', source_id: agent.id, cost_cents: be_positive)
    expect(conversation.messages.where(private: true).last.content).to include('Sofia', 'Olá!', 'Que horas abre?', 'Abrimos às 9h.')
    expect(CrmAiHandoff.where(conversation: conversation)).to be_empty
    expect(TwilioVoice::AiRecordingJob).to have_been_enqueued.with(call.id, 'start')
  ensure
    [twilio_io, openai_io].each { |io| io&.close unless io&.closed? }
  end

  it 'closes a stream without a valid token and saves nothing' do
    server, twilio_client, twilio_io = twilio_pair
    plug(twilio_client, twilio_io)
    twilio_client.on(:open) do
      twilio_client.text({ event: 'start', start: { streamSid: 'MZ1', callSid: call.provider_call_id,
                                                    customParameters: { token: 'forged' } } }.to_json)
    end
    allow(TwilioVoice::Ai::RealtimeSocket).to receive(:open)

    thread = Thread.new { described_class.new(channel_id: channel.id, twilio: server).run }
    pump(thread, { twilio_io => twilio_client }, 8)

    expect(thread).not_to be_alive
    expect(TwilioVoice::Ai::RealtimeSocket).not_to have_received(:open)
    expect(call.reload.details['ai']).to include('state' => 'answering')
  ensure
    twilio_io&.close unless twilio_io&.closed?
  end
end
