# Makes one HTTP call of a tool of another system (CrmAiTool) and returns its
# status and text. HTTP errors (4xx, 5xx) are answers: the caller decides what
# they mean (Crm::AiTools::HttpCall).
#
# Safety rules, the same as Integrations::ExternalContactLookup::Client:
# - the URL is checked by EndpointPolicy before the call and on every redirect;
# - SsrfFilter resolves DNS, refuses loopback, private, link-local (cloud metadata),
#   CGNAT and local IPv6 addresses and connects to the IP it checked (no DNS rebinding);
# - the secret header is dropped if a redirect goes to another origin; only GET follows
#   redirects, so a POST is never sent twice nor to another place;
# - 5 seconds in total, 100 KB at most, only text answers (JSON, text, XML), no cookies.
#
# stop_when: a block that reads the text received so far; when it says the answer is
# complete, the reading stops there (a stream of events of a server MCP may stay open).
class Crm::AiTools::HttpClient
  TOTAL_TIMEOUT = 5.seconds
  OPEN_TIMEOUT = 3
  READ_TIMEOUT = 4
  MAX_BYTES = 100.kilobytes
  MAX_REDIRECTS = 2
  USER_AGENT = 'Chatwoot-AiTool/1.0'.freeze
  TEXT_CONTENT_TYPE = %r{\A(?:application/(?:[\w.+-]+\+)?(?:json|xml)|text/[\w.+-]+)\z}
  VERBS = { 'GET' => :get, 'POST' => :post, 'PUT' => :put, 'PATCH' => :patch, 'DELETE' => :delete }.freeze

  class Error < StandardError
    def code
      self.class.name.demodulize.underscore.delete_suffix('_error')
    end
  end

  class UnsafeUrlError < Error; end
  class TimeoutError < Error; end
  class ConnectionError < Error; end
  class TooLargeError < Error; end
  class NotTextError < Error; end
  class RedirectError < Error; end

  # session_id: the Mcp-Session-Id header of the answer (Crm::AiTools::McpClient).
  Response = Data.define(:status, :body, :content_type, :session_id)

  # Raised by the reading to stop it once stop_when is satisfied.
  class Complete < StandardError; end
  private_constant :Complete

  def self.policy
    Integrations::ExternalContactLookup::EndpointPolicy
  end

  # headers: the headers of the tool (with the secret); sensitive: their names, dropped on a redirect to another origin.
  def initialize(method:, url:, headers: {}, body: nil, sensitive: [], stop_when: nil) # rubocop:disable Metrics/ParameterLists
    @verb = VERBS.fetch(method.to_s.upcase)
    @url = url.to_s
    @headers = headers
    @body = body
    @sensitive = sensitive.map { |name| name.to_s.downcase }
    @stop_when = stop_when
  end

  def perform
    raise UnsafeUrlError, 'blocked endpoint' unless self.class.policy.allowed?(@url)

    Timeout.timeout(TOTAL_TIMEOUT, TimeoutError) { request }
  rescue SsrfFilter::TooManyRedirects
    raise RedirectError, 'redirect'
  rescue SsrfFilter::InvalidUriScheme, SsrfFilter::PrivateIPAddress, SsrfFilter::UnresolvedHostname,
         SsrfFilter::CRLFInjection, SsrfFilter::CredentialLeakage, URI::InvalidURIError
    raise UnsafeUrlError, 'blocked endpoint'
  rescue Resolv::ResolvError, SocketError, OpenSSL::SSL::SSLError, IOError, SystemCallError
    raise ConnectionError, 'connection failed'
  rescue Net::OpenTimeout, Net::ReadTimeout
    raise TimeoutError, 'timeout'
  end

  private

  def request
    @received = +''
    response = SsrfFilter.public_send(@verb, @url, **options) do |res|
      @status = res.code.to_i
      @content_type = media_type(res['content-type'])
      @session_id = res['mcp-session-id']
      @received = read_response(res, @content_type)
    end
    raise RedirectError, 'redirect' if response.is_a?(Net::HTTPRedirection)

    received
  rescue Complete
    received
  end

  def received
    Response.new(status: @status, body: @received, content_type: @content_type, session_id: @session_id)
  end

  def options
    {
      scheme_whitelist: self.class.policy.allowed_schemes,
      max_redirects: @verb == :get ? MAX_REDIRECTS : 0,
      resolver: method(:resolve),
      headers: @headers.merge('Accept-Encoding' => 'identity', 'User-Agent' => USER_AGENT),
      body: @body,
      sensitive_headers: (@sensitive + %w[authorization cookie]).uniq,
      request_proc: method(:check_request!),
      http_options: { open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT }
    }.compact
  end

  # Called by SsrfFilter for the first request and for every redirect.
  def check_request!(request)
    return if self.class.policy.allowed?(request.uri.to_s)

    raise UnsafeUrlError, 'blocked redirect'
  end

  def resolve(hostname)
    raise UnsafeUrlError, 'blocked host' if self.class.policy.blocked_hostname?(hostname)

    SsrfFilter::DEFAULT_RESOLVER.call(hostname)
  end

  def read_response(res, content_type)
    return drain(res) if res.is_a?(Net::HTTPRedirection)
    raise TooLargeError, 'response too large' if res['content-length'].to_i > MAX_BYTES
    # An empty answer (204, or a body without type) is fine.
    return drain(res) if res.is_a?(Net::HTTPNoContent)
    raise NotTextError, 'not text' unless content_type.nil? || content_type.match?(TEXT_CONTENT_TYPE)

    read_limited(res)
  end

  def read_limited(res)
    body = +''
    res.read_body do |chunk|
      body << chunk
      raise TooLargeError, 'response too large' if body.bytesize > MAX_BYTES

      complete!(body) if @stop_when && !res.is_a?(Net::HTTPRedirection)
    end
    body.force_encoding(Encoding::UTF_8).scrub
  end

  def complete!(body)
    text = body.dup.force_encoding(Encoding::UTF_8).scrub
    return unless @stop_when.call(text)

    @received = text
    raise Complete
  end

  def drain(res)
    read_limited(res)
    +''
  end

  def media_type(value)
    value.to_s.split(';').first.to_s.strip.downcase.presence
  end
end
