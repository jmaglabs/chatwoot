# "Testar no navegador" of the "Atendimento por voz com IA" of an inbox: the administrator talks to the AI
# of the call with the computer microphone, with the saved settings, also while the AI is still off.
#
#   test = TwilioVoice::Ai::BrowserTest.new(channel)
#   test.start!   # => short-lived OpenAI secret + what the browser needs (TwilioVoice::Ai::Setup in mode 'test')
#   TwilioVoice::Ai::BrowserTest.finish!(channel, test_token, usage)  # the cost, once, in "Uso da IA"
#
# The browser talks to OpenAI Realtime by WebRTC with the client secret, which expires in SECRET_SECONDS
# and only opens a session with these instructions and tools; the account key never leaves the server.
# The browser reports the `usage` of each response and transcription at the end; the server prices them
# (TwilioVoice::Ai::Pricing) and saves one CrmAiUsage row (feature voice_call_test) per test token.
class TwilioVoice::Ai::BrowserTest
  URL = URI('https://api.openai.com/v1/realtime/client_secrets')
  FEATURE = 'voice_call_test'.freeze
  PURPOSE = 'twilio_voice_ai_browser_test'.freeze
  SECRET_SECONDS = 60
  HTTP_SECONDS = 10
  # A test longer than the call limit is not possible (the browser stops it); some slack for the report.
  TOKEN_SLACK = 10.minutes
  MAX_EVENTS = 500

  class Error < StandardError; end

  def self.finish!(channel, token, usage)
    data = verifier.verified(token.to_s, purpose: PURPOSE)
    return false unless data.is_a?(Hash) && data['channel_id'] == channel.id
    return false unless Redis::Alfred.set("#{PURPOSE}:#{data['nonce']}", 1, nx: true, ex: 1.day.to_i)

    new(channel).record_usage(data, usage.to_h)
    true
  rescue ActiveSupport::MessageVerifier::InvalidSignature, ArgumentError
    false
  end

  def self.verifier
    Rails.application.message_verifier(PURPOSE)
  end

  def initialize(channel)
    @channel = channel
    @setup = TwilioVoice::Ai::Setup.new(channel: channel, mode: TwilioVoice::Ai::Setup::TEST_MODE)
  end

  def start!
    raise Error, @setup.problem unless @setup.ready?

    secret = request_secret
    { client_secret: secret['value'], expires_at: secret['expires_at'], model: @setup.model, agent_name: @setup.agent.name,
      max_seconds: @setup.max_seconds, max_cost_cents: @setup.max_cost_cents,
      opening: TwilioVoice::Ai::Session.opening_response(@setup),
      farewells: TwilioVoice::Ai::Session::FAREWELLS.slice('handoff', 'ended'), test_token: issue_token }
  end

  def record_usage(data, usage)
    input = output = 0
    cents = 0.to_d
    Array(usage['responses']).first(MAX_EVENTS).each do |item|
      tokens_in, tokens_out, cost = TwilioVoice::Ai::Pricing.response(data['model'], plain(item))
      input += tokens_in
      output += tokens_out
      cents += cost
    end
    Array(usage['transcriptions']).first(MAX_EVENTS).each { |item| cents += TwilioVoice::Ai::Pricing.transcription(plain(item), 0) }
    CrmAiUsage.create!(account_id: @channel.account_id, feature: FEATURE, provider: TwilioVoice::Ai::Finisher::PROVIDER,
                       model: data['model'], status: 'ok', input_tokens: input, output_tokens: output, cost_cents: cents,
                       source_type: 'CrmAiAgent', source_id: data['agent_id'])
  end

  private

  def plain(item)
    item.respond_to?(:to_unsafe_h) ? item.to_unsafe_h : item.to_h
  end

  def issue_token
    self.class.verifier.generate({ 'channel_id' => @channel.id, 'agent_id' => @setup.agent.id, 'model' => @setup.model,
                                   'nonce' => SecureRandom.hex(12) },
                                 expires_in: @setup.max_seconds.seconds + TOKEN_SLACK, purpose: PURPOSE)
  end

  def request_secret
    response = Net::HTTP.start(URL.host, URL.port, use_ssl: true, open_timeout: HTTP_SECONDS, read_timeout: HTTP_SECONDS) do |http|
      request = Net::HTTP::Post.new(URL, 'Authorization' => "Bearer #{@setup.api_key}", 'Content-Type' => 'application/json')
      request.body = secret_body.to_json
      http.request(request)
    end
    body = JSON.parse(response.body.to_s)
    raise Error, 'provider_error' unless response.is_a?(Net::HTTPSuccess) && body['value'].present?

    body
  rescue JSON::ParserError, SystemCallError, SocketError, IOError, OpenSSL::SSL::SSLError, Timeout::Error => e
    Rails.logger.warn("[TWILIO_VOICE_AI] browser test secret failed channel_id=#{@channel.id}: #{e.class.name}")
    raise Error, 'provider_unreachable'
  end

  # Same session as a phone call (TwilioVoice::Ai::Session#session_config), with the browser audio of WebRTC.
  def secret_body
    { expires_after: { anchor: 'created_at', seconds: SECRET_SECONDS },
      session: {
        type: 'realtime', model: @setup.model, instructions: @setup.instructions, output_modalities: ['audio'], tools: @setup.tools,
        audio: {
          input: { transcription: { model: TwilioVoice::Ai::Pricing::TRANSCRIBE_MODEL, language: @setup.transcription_language },
                   turn_detection: { type: 'server_vad', create_response: true, interrupt_response: true } },
          output: { voice: @setup.voice }
        }
      } }
  end
end
