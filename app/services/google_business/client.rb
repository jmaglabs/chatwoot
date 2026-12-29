# Business Profile APIs (REST) with the login of the account
# (GoogleBusinessConnection). Reads only: nothing here can change a profile.
# Tokens go in the headers or in the body, never in a URL, a log line or an
# error message. Anything that is not an answer raises GoogleBusiness::Error.
class GoogleBusiness::Client
  TOKEN_URL = 'https://oauth2.googleapis.com/token'.freeze
  ACCOUNTS_API = 'mybusinessaccountmanagement.googleapis.com'.freeze
  LOCATIONS_API = 'mybusinessbusinessinformation.googleapis.com'.freeze
  # The most Google takes in one page of each list.
  ACCOUNTS_PAGE = 20
  LOCATIONS_PAGE = 100
  LOCATION_FIELDS = 'name,title,storefrontAddress,metadata'.freeze
  OPEN_TIMEOUT = 2
  READ_TIMEOUT = 5
  # No new call after this: the server stops a request of the screen at 15 s.
  TIME_LIMIT = 7.seconds

  def initialize(refresh_token)
    @refresh_token = refresh_token
    @deadline = TIME_LIMIT.from_now
  end

  # [{ 'name' => 'accounts/1', 'accountName' => '...', 'type' => '...' }, ...]
  def accounts
    list(ACCOUNTS_API, 'accounts', 'accounts', pageSize: ACCOUNTS_PAGE)
  end

  # [{ 'name' => 'locations/2', 'title' => '...', 'storefrontAddress' => {...}, 'metadata' => {...} }, ...]
  def locations(account_name)
    list(LOCATIONS_API, "#{account_name}/locations", 'locations', pageSize: LOCATIONS_PAGE, readMask: LOCATION_FIELDS)
  end

  private

  def list(api, path, key, **query)
    items = []
    page_token = nil
    loop do
      page = read(api, path, { **query, pageToken: page_token }.compact)
      items.concat(Array(page[key]).grep(Hash))
      page_token = page['nextPageToken'].presence
      return items if page_token.nil?
    end
  end

  def read(api, path, query)
    headers = { 'Authorization' => "Bearer #{access_token}" }
    response = call(:get, "https://#{api}/v1/#{path}", query: query, headers: headers)
    body = parse(response.body)
    return body if response.success?

    raise GoogleBusiness::Refusal.new(response.code, body, api: api).error
  end

  # Lasts one hour, longer than one reading.
  def access_token
    @access_token ||= begin
      response = call(:post, TOKEN_URL, body: {
                        client_id: GlobalConfigService.load('GOOGLE_OAUTH_CLIENT_ID', nil),
                        client_secret: GlobalConfigService.load('GOOGLE_OAUTH_CLIENT_SECRET', nil),
                        refresh_token: @refresh_token, grant_type: 'refresh_token'
                      })
      body = parse(response.body)
      body['access_token'].presence || raise(GoogleBusiness::Error, token_refusal(body['error']))
    end
  end

  def token_refusal(code)
    case code
    when 'invalid_grant' then :token_refused
    when 'invalid_client', 'unauthorized_client' then :oauth_app_refused
    else :unreachable
    end
  end

  def call(method, url, **)
    raise GoogleBusiness::Error, :too_slow if @deadline.past?

    HTTParty.public_send(method, url, open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT, **)
  rescue Net::ReadTimeout, *MetaCapi::Client::NETWORK_ERRORS
    raise GoogleBusiness::Error, :unreachable
  end

  def parse(body)
    parsed = JSON.parse(body.to_s)
    parsed.is_a?(Hash) ? parsed : {}
  rescue JSON::ParserError
    {}
  end
end
