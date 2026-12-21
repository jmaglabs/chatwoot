# HTTP client shared by the QR provider adapters: JSON in and out, short timeouts, no redirects
# (a key must never follow a request to another address) and one error class for every failure.
class Whatsapp::Qr::Client
  class Error < StandardError
    attr_reader :status

    def initialize(message, status: nil)
      @status = status
      super(message)
    end

    def not_found?
      status == 404
    end

    def conflict?
      status == 409
    end
  end

  class NotConfiguredError < Error; end

  OPEN_TIMEOUT = 5
  READ_TIMEOUT = 30
  SEND_TIMEOUT = 90

  attr_reader :base_url

  def initialize(base_url:, headers:, label:)
    @base_url = base_url.to_s.strip.delete_suffix('/')
    @headers = headers.compact_blank
    @label = label
    raise NotConfiguredError, "#{label} is not configured" if @base_url.blank? || @headers.blank?
  end

  def get(path, query: nil)
    request(:get, path, query: query)
  end

  def post(path, body = {}, timeout: READ_TIMEOUT)
    request(:post, path, body: body, timeout: timeout)
  end

  def put(path, body = {})
    request(:put, path, body: body)
  end

  def delete(path)
    request(:delete, path)
  end

  def request(method, path, body: nil, query: nil, timeout: READ_TIMEOUT)
    options = { headers: request_headers, open_timeout: OPEN_TIMEOUT, read_timeout: timeout, follow_redirects: false }
    options[:body] = body.to_json unless body.nil?
    options[:query] = query if query.present?
    response = HTTParty.public_send(method, "#{base_url}#{path}", options)
    raise Error.new(error_message(response), status: response.code) unless response.success?

    response.parsed_response
  rescue HTTParty::Error, SocketError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError, JSON::ParserError => e
    raise Error, "#{@label} request failed: #{e.class.name}"
  end

  private

  def request_headers
    @headers.merge('Content-Type' => 'application/json', 'Accept' => 'application/json')
  end

  # Error replies come in several shapes: { message }, { error }, { response: { message: [...] } }.
  def error_message(response)
    ["#{@label} returned HTTP #{response.code}", error_detail(response.parsed_response).to_s.truncate(200).presence].compact.join(': ')
  rescue StandardError
    "#{@label} returned HTTP #{response.code}"
  end

  def error_detail(parsed)
    return unless parsed.is_a?(Hash)

    detail = parsed.dig('response', 'message') || parsed['message'] || parsed['error']
    detail = detail.map { |item| detail_text(item) }.join(', ') if detail.is_a?(Array)
    detail if detail.is_a?(String)
  end

  def detail_text(item)
    item.is_a?(Hash) ? item.values.join(' ') : item.to_s
  end
end
