# One voice service with the key of the account. Subclasses call the API:
# #speak returns the audio bytes, #voices the list of voices, #test_connection
# nil when the key works.
#
# Errors become a Crm::Ai::Voice::Provider::Error with a code the screen
# translates (CODES); the key is never written in a log or a message. The
# addresses are fixed per service.
class Crm::Ai::Voice::Provider
  Voice = Data.define(:id, :name, :description)

  CODES = %w[no_key invalid_key no_credits rate_limited timeout unavailable bad_answer audio_format].freeze
  OPEN_TIMEOUT = 3
  READ_TIMEOUT = 25
  TOTAL_TIMEOUT = 30.seconds
  MAX_AUDIO_BYTES = 8.megabytes
  MAX_JSON_BYTES = 2.megabytes
  USER_AGENT = 'Chatwoot-AiVoice/1.0'.freeze
  GENDERS = %w[female male neutral].freeze

  class Error < StandardError
    attr_reader :code

    def initialize(code)
      @code = CODES.include?(code.to_s) ? code.to_s : 'unavailable'
      super(@code)
    end
  end

  def self.default_voice
    raise NotImplementedError
  end

  # Model saved in the usage rows and priced in Crm::Ai::Pricing::VOICE.
  def self.model
    raise NotImplementedError
  end

  # Every model of the service, for its prices on the screen.
  def self.models
    [model]
  end

  # The model that reads with this voice of the agent.
  def self.model_for(_voice)
    model
  end

  # Whether the speed of the agent changes the reading.
  def self.speed?
    true
  end

  def initialize(api_key)
    @api_key = api_key.to_s
  end

  # Audio bytes of the text.
  def speak(_text, voice:, speed:)
    raise NotImplementedError
  end

  # [Voice]
  def voices
    raise NotImplementedError
  end

  # nil when the key works, else the error code. A call that costs nothing.
  def test_connection
    raise NotImplementedError
  end

  private

  # "Voz feminina" and so on, in the language of the screen; nil for anything else.
  def gender_text(gender)
    key = gender.to_s.downcase
    I18n.t("crm_ai_agents.voice.genders.#{key}") if GENDERS.include?(key)
  end

  def post(url, body, headers, max_bytes: MAX_AUDIO_BYTES)
    uri = URI(url)
    request = Net::HTTP::Post.new(uri)
    request.body = body.to_json
    request['Content-Type'] = 'application/json'
    perform(uri, request, headers, max_bytes).body.to_s.b
  end

  def get_json(url, params, headers)
    uri = URI(url)
    uri.query = URI.encode_www_form(params) if params.present?
    body = perform(uri, Net::HTTP::Get.new(uri), headers.merge('Accept' => 'application/json'), MAX_JSON_BYTES).body
    JSON.parse(body.to_s)
  rescue JSON::ParserError
    raise Error, 'bad_answer'
  end

  def perform(uri, request, headers, max_bytes)
    headers.merge('User-Agent' => USER_AGENT).each { |name, value| request[name] = value }
    response = Timeout.timeout(TOTAL_TIMEOUT) do
      Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == 'https', open_timeout: OPEN_TIMEOUT,
                                          read_timeout: READ_TIMEOUT, write_timeout: READ_TIMEOUT) { |http| http.request(request) }
    end
    check!(response, max_bytes)
    response
  rescue Timeout::Error # Net::OpenTimeout, ReadTimeout and WriteTimeout too
    raise Error, 'timeout'
  rescue SocketError, OpenSSL::SSL::SSLError, IOError, SystemCallError
    raise Error, 'unavailable'
  end

  def check!(response, max_bytes)
    status = response.code.to_i
    raise Error, error_code(status, response.body.to_s) unless status.between?(200, 299)
    raise Error, 'bad_answer' if response.body.to_s.bytesize > max_bytes || response.body.to_s.empty?
  end

  def error_code(status, _body)
    case status
    when 401, 403 then 'invalid_key'
    when 402 then 'no_credits'
    when 429 then 'rate_limited'
    when 408, 504 then 'timeout'
    else 'unavailable'
    end
  end
end
