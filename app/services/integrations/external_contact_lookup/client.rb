# Calls the customer's endpoint with GET and returns the raw JSON text.
#
# Safety rules (see EndpointPolicy and the task spec):
# - the URL is checked before the request and again on every redirect (at most 3);
# - SsrfFilter resolves DNS, refuses loopback, private, link-local, CGNAT and local IPv6
#   addresses and connects to the IP it checked, so DNS rebinding does not work;
# - the Authorization header is dropped if a redirect goes to another origin;
# - 5 seconds in total, 100 KB at most, JSON only, no cookies.
class Integrations::ExternalContactLookup::Client
  TOTAL_TIMEOUT = 5.seconds
  OPEN_TIMEOUT = 3
  READ_TIMEOUT = 4
  MAX_BYTES = 100.kilobytes
  MAX_REDIRECTS = 3
  JSON_CONTENT_TYPE = %r{\Aapplication/(?:[\w.+-]+\+)?json\z}

  class Error < StandardError
    def code
      self.class.name.demodulize.underscore.delete_suffix('_error')
    end
  end

  class UnsafeUrlError < Error; end
  class TimeoutError < Error; end
  class ConnectionError < Error; end
  class UnauthorizedError < Error; end
  class TooLargeError < Error; end
  class NotJsonError < Error; end
  class TooManyRedirectsError < Error; end

  class HttpStatusError < Error
    attr_reader :status

    def initialize(status)
      @status = status
      super("HTTP #{status}")
    end
  end

  Response = Data.define(:status, :body)

  def initialize(endpoint_url:, token:)
    @endpoint_url = endpoint_url.to_s.strip
    @token = token.to_s
  end

  # params: { phone:, email:, identifier: } with blank values already removed.
  def get(params)
    raise UnsafeUrlError, 'blocked endpoint' unless Integrations::ExternalContactLookup::EndpointPolicy.allowed?(@endpoint_url)

    Timeout.timeout(TOTAL_TIMEOUT, TimeoutError) { perform(request_url(params)) }
  rescue SsrfFilter::TooManyRedirects
    raise TooManyRedirectsError, 'too many redirects'
  rescue SsrfFilter::InvalidUriScheme, SsrfFilter::PrivateIPAddress, SsrfFilter::UnresolvedHostname,
         SsrfFilter::CRLFInjection, SsrfFilter::CredentialLeakage, URI::InvalidURIError
    raise UnsafeUrlError, 'blocked endpoint'
  rescue Resolv::ResolvError, SocketError, OpenSSL::SSL::SSLError, IOError, SystemCallError
    raise ConnectionError, 'connection failed'
  rescue Net::OpenTimeout, Net::ReadTimeout
    raise TimeoutError, 'timeout'
  end

  private

  def perform(url)
    body = +''
    response = SsrfFilter.get(url, **request_options) { |res| body = read_response(res) }
    raise TooManyRedirectsError, 'too many redirects' if response.is_a?(Net::HTTPRedirection)

    Response.new(status: response.code.to_i, body: body)
  end

  def request_options
    {
      scheme_whitelist: Integrations::ExternalContactLookup::EndpointPolicy.allowed_schemes,
      max_redirects: MAX_REDIRECTS,
      resolver: method(:resolve),
      headers: {
        'Authorization' => "Bearer #{@token}",
        'Accept' => 'application/json',
        'Accept-Encoding' => 'identity',
        'User-Agent' => 'Chatwoot-ExternalContactLookup/1.0'
      },
      sensitive_headers: %w[authorization cookie],
      request_proc: method(:check_request!),
      http_options: { open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT }
    }
  end

  # Called by SsrfFilter for the first request and for every redirect.
  def check_request!(request)
    return if Integrations::ExternalContactLookup::EndpointPolicy.allowed?(request.uri.to_s)

    raise UnsafeUrlError, 'blocked redirect'
  end

  def resolve(hostname)
    raise UnsafeUrlError, 'blocked host' if Integrations::ExternalContactLookup::EndpointPolicy.blocked_hostname?(hostname)

    SsrfFilter::DEFAULT_RESOLVER.call(hostname)
  end

  def read_response(res)
    return drain(res) if res.is_a?(Net::HTTPRedirection)
    raise UnauthorizedError, 'unauthorized' if [401, 403].include?(res.code.to_i)
    raise HttpStatusError, res.code.to_i unless res.is_a?(Net::HTTPSuccess)
    raise TooLargeError, 'response too large' if res['content-length'].to_i > MAX_BYTES
    raise NotJsonError, 'not json' unless json_content_type?(res['content-type'])

    read_limited(res)
  end

  def read_limited(res)
    body = +''
    res.read_body do |chunk|
      body << chunk
      raise TooLargeError, 'response too large' if body.bytesize > MAX_BYTES
    end
    body.force_encoding(Encoding::UTF_8)
  end

  # Redirect bodies are read and dropped, with the same size limit.
  def drain(res)
    read_limited(res)
    +''
  end

  def json_content_type?(value)
    value.to_s.split(';').first.to_s.strip.downcase.match?(JSON_CONTENT_TYPE)
  end

  def request_url(params)
    uri = URI.parse(@endpoint_url)
    query = URI.decode_www_form(uri.query.to_s) + params.compact_blank.map { |key, value| [key.to_s, value.to_s] }
    uri.query = URI.encode_www_form(query).presence
    uri.to_s
  end
end
