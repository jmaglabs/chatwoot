# One web search service with the key of the account. Subclasses call the API
# and turn its answer into Results (search) and a Page (read).
#
# Errors become a Crm::Ai::WebSearch::Provider::Error with a code the screen
# translates (CODES); the key is never written in a log or a message. The
# addresses are fixed per service: nothing the model writes becomes a host.
class Crm::Ai::WebSearch::Provider
  Result = Data.define(:title, :url, :snippet)
  Page = Data.define(:title, :url, :text)

  CODES = %w[no_key invalid_key no_credits rate_limited timeout unavailable bad_answer no_page unsupported monthly_limit].freeze
  OPEN_TIMEOUT = 3
  READ_TIMEOUT = 12
  TOTAL_TIMEOUT = 15.seconds
  MAX_BYTES = 1.megabyte
  USER_AGENT = 'Chatwoot-AiWebSearch/1.0'.freeze

  class Error < StandardError
    attr_reader :code

    def initialize(code)
      @code = CODES.include?(code.to_s) ? code.to_s : 'unavailable'
      super(@code)
    end
  end

  def self.reads_pages?
    false
  end

  def initialize(api_key)
    @api_key = api_key.to_s
  end

  # Returns [Result] (at most limit).
  def search(_query, limit:)
    raise NotImplementedError
  end

  # Returns a Page with the text of the page.
  def read(_url)
    raise Error, 'unsupported'
  end

  # nil when the key works, else the error code. The smallest call of the service.
  def test_connection
    search('Chatwoot', limit: 1)
    nil
  rescue Error => e
    e.code
  end

  private

  def post_json(url, body, headers = {})
    uri = URI(url)
    request = Net::HTTP::Post.new(uri)
    request.body = body.to_json
    request['Content-Type'] = 'application/json'
    perform(uri, request, headers)
  end

  def get_json(url, params, headers = {})
    uri = URI(url)
    uri.query = URI.encode_www_form(params)
    perform(uri, Net::HTTP::Get.new(uri), headers)
  end

  def perform(uri, request, headers)
    headers.merge('Accept' => 'application/json', 'User-Agent' => USER_AGENT).each { |name, value| request[name] = value }
    response = Timeout.timeout(TOTAL_TIMEOUT) do
      Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == 'https', open_timeout: OPEN_TIMEOUT,
                                          read_timeout: READ_TIMEOUT, write_timeout: READ_TIMEOUT) { |http| http.request(request) }
    end
    check!(response)
    parse(response.body)
  rescue Timeout::Error # Net::OpenTimeout, ReadTimeout and WriteTimeout too
    raise Error, 'timeout'
  rescue SocketError, OpenSSL::SSL::SSLError, IOError, SystemCallError
    raise Error, 'unavailable'
  end

  def check!(response)
    status = response.code.to_i
    raise Error, error_code(status, response.body.to_s) unless status.between?(200, 299)
    raise Error, 'bad_answer' if response.body.to_s.bytesize > MAX_BYTES
  end

  # Subclasses that answer a bad key with another status override this.
  def error_code(status, _body)
    case status
    when 401, 403 then 'invalid_key'
    when 402 then 'no_credits'
    when 429 then 'rate_limited'
    when 408, 504 then 'timeout'
    else 'unavailable'
    end
  end

  def parse(body)
    JSON.parse(body.to_s)
  rescue JSON::ParserError
    raise Error, 'bad_answer'
  end

  def result(title, url, snippet)
    url = url.to_s.strip
    return if url.blank?

    Result.new(title: title.to_s.squish.first(200), url: url.first(2048), snippet: snippet.to_s.squish.first(500))
  end

  def bearer
    { 'Authorization' => "Bearer #{@api_key}" }
  end
end
