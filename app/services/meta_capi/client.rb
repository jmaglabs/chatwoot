# Thin Graph API client for the Conversions API and the ad spend. The account token goes only
# in the Authorization header: it is never put in a URL, a log line or an
# error message. Every call returns a Result; network errors do not raise.
class MetaCapi::Client
  GRAPH_VERSION = 'v27.0'.freeze
  BASE_URL = "https://graph.facebook.com/#{GRAPH_VERSION}".freeze
  OPEN_TIMEOUT = 2
  READ_TIMEOUT = 5
  NETWORK_ERRORS = [Net::OpenTimeout, Net::ReadTimeout, SocketError, Errno::ECONNREFUSED, Errno::ECONNRESET,
                    Errno::EHOSTUNREACH, OpenSSL::SSL::SSLError, HTTParty::Error].freeze

  Result = Struct.new(:ok, :status, :body, :error_code, :error_subcode, :error_message, :fbtrace_id, :headers, keyword_init: true) do
    def network_error?
      status.nil?
    end

    def read_timeout?
      network_error? && error_message == 'Net::ReadTimeout'
    end

    # 401, OAuthException 190 (expired or revoked token) or 102 (session).
    def token_refused?
      status == 401 || [190, 102].include?(error_code)
    end

    # Permission errors: 10, 200-299.
    def permission_missing?
      error_code == 10 || (200..299).cover?(error_code.to_i)
    end

    # Worth trying again later: network, timeouts, 5xx, rate limits (4, 17, 32, 613).
    def retryable?
      network_error? || status.to_i >= 500 || [4, 17, 32, 613].include?(error_code)
    end
  end

  def initialize(access_token, read_timeout: READ_TIMEOUT)
    @access_token = access_token.to_s
    @read_timeout = read_timeout
  end

  def get(path, query = {})
    request(:get, path, query: query)
  end

  def post(path, body = {})
    request(:post, path, body: body.to_json)
  end

  # POST /{dataset_id}/events. test_event_code sends to Events Manager > Test events.
  def send_events(dataset_id, events, test_event_code: nil)
    body = { data: events }
    body[:test_event_code] = test_event_code if test_event_code.present?
    post("/#{dataset_id}/events", body)
  end

  private

  def request(method, path, **)
    response = HTTParty.public_send(method, "#{BASE_URL}#{path}", headers: headers, open_timeout: OPEN_TIMEOUT, read_timeout: @read_timeout, **)
    result_from(response)
  rescue *NETWORK_ERRORS => e
    Result.new(ok: false, status: nil, body: {}, error_message: e.class.name)
  end

  def headers
    { 'Authorization' => "Bearer #{@access_token}", 'Content-Type' => 'application/json', 'Accept' => 'application/json' }
  end

  def result_from(response)
    body = parse(response.body)
    error = body['error'].is_a?(Hash) ? body['error'] : {}
    Result.new(
      ok: response.success? && error.blank?, status: response.code, body: body,
      error_code: error['code'], error_subcode: error['error_subcode'],
      error_message: scrub(error['error_user_msg'].presence || error['message']),
      fbtrace_id: error['fbtrace_id'].presence || body['fbtrace_id'], headers: response.headers.to_h
    )
  end

  def parse(text)
    parsed = JSON.parse(text.to_s)
    parsed.is_a?(Hash) ? parsed : { 'data' => parsed }
  rescue JSON::ParserError
    {}
  end

  # Meta never echoes the token, but a message is shown on screen: be safe.
  def scrub(message)
    return if message.blank?

    text = message.to_s
    text = text.gsub(@access_token, '[FILTRADO]') if @access_token.present?
    text.truncate(255)
  end
end
