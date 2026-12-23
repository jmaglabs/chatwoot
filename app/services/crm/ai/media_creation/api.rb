# The OpenRouter calls of Imagens e vídeos, with the account's key. Only the
# paths of the docs, always on openrouter.ai: a link that comes in an answer is
# never followed.
#
#   api = Crm::Ai::MediaCreation::Api.new(key.api_key)
#   api.image(model: 'google/gemini-2.5-flash-image', prompt: '...', aspect_ratio: '1:1')
#   # => { bytes:, content_type:, cost_usd: }
#   api.submit_video(model: 'google/veo-3.1', prompt: '...', duration: 4) # => { id:, status: }
#   api.video(id) # => { status:, cost_usd:, error: }
#   api.video_content(id) # => MP4 bytes
#
# Errors raise Error with a short code (unauthorized, no_credits, rate_limited,
# refused, server_error, timeout, connection, bad_answer, too_large); the prompt
# and the answer are never written in a log.
class Crm::Ai::MediaCreation::Api
  class Error < StandardError
    attr_reader :code

    def initialize(code)
      @code = code
      super(code)
    end
  end

  OPEN_TIMEOUT = 5
  IMAGE_TIMEOUT = 120
  READ_TIMEOUT = 30
  CONTENT_TIMEOUT = 120
  # An image in base64 is a third bigger than the file.
  MAX_JSON_BYTES = 12.megabytes
  USER_AGENT = 'Chatwoot-AiMedia/1.0'.freeze
  NETWORK_ERRORS = [SocketError, Errno::ECONNREFUSED, Errno::ECONNRESET, Errno::EHOSTUNREACH, OpenSSL::SSL::SSLError, EOFError].freeze

  def initialize(api_key)
    @api_key = api_key.to_s
  end

  def image(model:, prompt:, aspect_ratio: nil, output_format: nil)
    body = { model: model, prompt: prompt, response_format: 'b64_json', n: 1, aspect_ratio: aspect_ratio, output_format: output_format }
    data = json(post('/images', body.compact, IMAGE_TIMEOUT))
    item = Array(data['data']).first
    raise Error, 'bad_answer' unless item.is_a?(Hash) && item['b64_json'].present?

    { bytes: Base64.decode64(item['b64_json'].to_s), content_type: item['media_type'].to_s.downcase, cost_usd: data.dig('usage', 'cost') }
  end

  def submit_video(model:, prompt:, duration: nil, aspect_ratio: nil)
    data = json(post('/videos', { model: model, prompt: prompt, duration: duration, aspect_ratio: aspect_ratio }.compact, READ_TIMEOUT))
    id = data['id'].to_s
    raise Error, 'bad_answer' unless id.match?(Crm::Ai::MediaCreation::JOB_ID_FORMAT)

    { id: id, status: data['status'].to_s }
  end

  def video(id)
    data = json(get("/videos/#{checked(id)}", READ_TIMEOUT))
    { status: data['status'].to_s, cost_usd: data.dig('usage', 'cost'), error: data['error'].is_a?(Hash) ? data['error']['code'] : nil }
  end

  def video_content(id)
    response = get("/videos/#{checked(id)}/content?index=0", CONTENT_TIMEOUT, limit: Crm::Ai::MediaCreation::MAX_VIDEO_BYTES)
    raise Error, 'bad_answer' if response.body.to_s.empty?

    response.body
  end

  private

  def checked(id)
    raise Error, 'bad_answer' unless id.to_s.match?(Crm::Ai::MediaCreation::JOB_ID_FORMAT)

    id
  end

  def post(path, body, timeout)
    request = Net::HTTP::Post.new(uri(path))
    request['Content-Type'] = 'application/json'
    request.body = body.to_json
    send_request(request, timeout, MAX_JSON_BYTES)
  end

  def get(path, timeout, limit: MAX_JSON_BYTES)
    send_request(Net::HTTP::Get.new(uri(path)), timeout, limit)
  end

  def uri(path)
    URI("#{Crm::Ai::MediaCreation::BASE_URL}#{path}")
  end

  def send_request(request, timeout, limit)
    request['Authorization'] = "Bearer #{@api_key}"
    request['Accept'] ||= 'application/json'
    request['User-Agent'] = USER_AGENT
    response = Net::HTTP.start(request.uri.host, request.uri.port, use_ssl: true, open_timeout: OPEN_TIMEOUT, read_timeout: timeout) do |http|
      http.request(request) { |answer| read_limited(answer, limit) }
    end
    check(response)
  rescue Net::OpenTimeout, Net::ReadTimeout
    raise Error, 'timeout'
  rescue *NETWORK_ERRORS
    raise Error, 'connection'
  end

  # Stops reading past the limit, so a huge answer never fills the memory.
  def read_limited(response, limit)
    body = +''
    response.read_body do |chunk|
      body << chunk
      raise Error, 'too_large' if body.bytesize > limit
    end
    response.instance_variable_set(:@body, body)
  end

  def check(response)
    status = response.code.to_i
    return response if status.between?(200, 299)

    raise Error, code_for(status)
  end

  def code_for(status)
    case status
    when 401, 403 then 'unauthorized'
    when 402 then 'no_credits'
    when 429 then 'rate_limited'
    when 400..499 then 'refused'
    else 'server_error'
    end
  end

  def json(response)
    data = JSON.parse(response.body.to_s)
    raise Error, 'bad_answer' unless data.is_a?(Hash)

    data
  rescue JSON::ParserError
    raise Error, 'bad_answer'
  end
end
