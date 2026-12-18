# Google Ads API (REST) with the login of the account (CrmGoogleConnection).
# Reads only: the two calls here are the list of ad accounts and the report
# query, and nothing in this class can create or change something at Google.
# Tokens go in the headers or in the body, never in a URL, a log line or an
# error message. Anything that is not an answer raises Crm::AdSpend::Error.
class Crm::AdSpend::GoogleClient
  BASE_URL = 'https://googleads.googleapis.com/v26'.freeze
  TOKEN_URL = 'https://oauth2.googleapis.com/token'.freeze
  OPEN_TIMEOUT = 2
  # Google does not say how long to wait, only to wait longer each time.
  LIMIT_WAIT = 1.hour

  def initialize(connection, read_timeout:)
    @connection = connection
    @locale = connection.account.locale
    @read_timeout = read_timeout
  end

  # Ids of the ad accounts (and managers) the login reaches directly.
  def accessible_ids
    Array(request(:get, '/customers:listAccessibleCustomers')['resourceNames']).filter_map { |name| name.to_s[%r{\Acustomers/(\d+)\z}, 1] }
  end

  # One page of a report query: { 'results' => [...], 'nextPageToken' => '...' }
  def search(customer_id, query, login_id: nil, page_token: nil)
    headers = login_id.present? ? { 'login-customer-id' => login_id } : {}
    request(:post, "/customers/#{customer_id}/googleAds:search", headers: headers, body: { query: query, pageToken: page_token }.compact.to_json)
  end

  private

  def request(method, path, headers: {}, **)
    headers = headers.merge('Authorization' => "Bearer #{access_token}", 'Content-Type' => 'application/json')
    response = call(method, "#{BASE_URL}#{path}", headers: headers, **)
    body = parse(response.body)
    return body if response.success? && !body.key?('error')

    raise_error(response, body)
  end

  # Lasts one hour, longer than one reading.
  def access_token
    @access_token ||= begin
      response = call(:post, TOKEN_URL, body: {
                        client_id: GlobalConfigService.load('GOOGLE_OAUTH_CLIENT_ID', nil),
                        client_secret: GlobalConfigService.load('GOOGLE_OAUTH_CLIENT_SECRET', nil),
                        refresh_token: @connection.refresh_token, grant_type: 'refresh_token'
                      })
      body = parse(response.body)
      body['access_token'].presence || raise_token_error(response, body)
    end
  end

  def call(method, url, **)
    HTTParty.public_send(method, url, open_timeout: OPEN_TIMEOUT, read_timeout: @read_timeout, **)
  rescue Net::ReadTimeout
    raise error(url == TOKEN_URL ? :unavailable : :too_much_data, 'Net::ReadTimeout')
  rescue *MetaCapi::Client::NETWORK_ERRORS => e
    raise error(:unavailable, e.class.name)
  end

  def raise_token_error(response, body)
    raise error(:token_refused, text(:token_refused)) if body['error'] == 'invalid_grant'
    raise error(:not_ready, text(:oauth_app_refused)) if %w[invalid_client unauthorized_client].include?(body['error'])

    raise error(:unavailable, "HTTP #{response.code}")
  end

  def raise_error(response, body)
    refusal = Crm::AdSpend::GoogleRefusal.new(response.code, body)
    raise error(refusal.reason, refusal.text_key ? text(refusal.text_key) : refusal.message)
  end

  def error(reason, message)
    Crm::AdSpend::Error.new(reason, scrub(message), retry_at: reason == :limit ? LIMIT_WAIT.from_now : nil)
  end

  def text(key)
    I18n.with_locale(@locale) { CrmGoogleConnection.error_text(key) }
  end

  def parse(body)
    parsed = JSON.parse(body.to_s)
    parsed.is_a?(Hash) ? parsed : {}
  rescue JSON::ParserError
    {}
  end

  # Google does not echo tokens, but the message is shown on screen: be safe.
  def scrub(message)
    [@access_token, @connection.refresh_token].compact_blank.reduce(message.to_s) { |text, secret| text.gsub(secret, '[FILTRADO]') }.truncate(255)
  end
end
