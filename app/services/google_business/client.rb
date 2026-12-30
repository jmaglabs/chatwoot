# Business Profile APIs (REST) with the login of the account
# (GoogleBusinessConnection). Only `reply` and `delete_reply` change something in
# Google, once per call: nothing here tries again.
# Tokens go in the headers or in the body, never in a URL, a log line or an
# error message. Anything that is not an answer raises GoogleBusiness::Error.
class GoogleBusiness::Client
  TOKEN_URL = 'https://oauth2.googleapis.com/token'.freeze
  ACCOUNTS_API = 'mybusinessaccountmanagement.googleapis.com'.freeze
  LOCATIONS_API = 'mybusinessbusinessinformation.googleapis.com'.freeze
  REVIEWS_API = 'mybusiness.googleapis.com'.freeze
  VERSIONS = { REVIEWS_API => 'v4' }.freeze
  # The most Google takes in one page of each list.
  ACCOUNTS_PAGE = 20
  LOCATIONS_PAGE = 100
  REVIEWS_PAGE = 50
  LOCATION_FIELDS = 'name,title,storefrontAddress,metadata'.freeze
  OPEN_TIMEOUT = 2
  READ_TIMEOUT = 5
  # No new call after this: the server stops a request of the screen at 15 s.
  TIME_LIMIT = 7.seconds
  NETWORK_ERRORS = [*MetaCapi::Client::NETWORK_ERRORS, Net::WriteTimeout, Net::HTTPBadResponse, IOError, SystemCallError].freeze

  def initialize(refresh_token, time_limit: TIME_LIMIT)
    @refresh_token = refresh_token
    @deadline = time_limit.from_now
  end

  # [{ 'name' => 'accounts/1', 'accountName' => '...', 'type' => '...' }, ...]
  def accounts
    @accounts ||= list(ACCOUNTS_API, 'accounts', 'accounts', pageSize: ACCOUNTS_PAGE)
  end

  # Which Google account this login is, or {} when Google does not say. Each Google account
  # has its own personal one in the list, named after the person.
  def owner
    personal = accounts.find { |account| account['type'] == 'PERSONAL' && account['name'].present? }
    return {} if personal.nil?

    { google_account_name: personal['name'], google_account_title: personal['accountName'].to_s.truncate(255).presence }
  end

  # [{ 'name' => 'locations/2', 'title' => '...', 'storefrontAddress' => {...}, 'metadata' => {...} }, ...]
  def locations(account_name)
    @locations ||= {}
    @locations[account_name] ||= list(LOCATIONS_API, "#{account_name}/locations", 'locations',
                                      pageSize: LOCATIONS_PAGE, readMask: LOCATION_FIELDS)
  end

  # Yields each page of the reviews of a profile ('accounts/1/locations/2'), the
  # last changed first, with the average and the total of Google, and the time just
  # before asking for it. The block returns false to stop.
  def each_review_page(profile_path)
    page_token = nil
    loop do
      asked_at = Time.current
      page = request(:get, REVIEWS_API, "#{profile_path}/reviews",
                     query: { pageSize: REVIEWS_PAGE, orderBy: 'updateTime desc', pageToken: page_token }.compact)
      page_token = page['nextPageToken'].presence
      return if yield(page, asked_at) == false || page_token.nil?
    end
  end

  # One review. Google does not say here if the answer was approved.
  def review(review_path)
    request(:get, REVIEWS_API, review_path)
  end

  # Writes the public answer, or changes the one that is there.
  def reply(review_path, text)
    request(:put, REVIEWS_API, "#{review_path}/reply", body: { comment: text }.to_json)
  end

  def delete_reply(review_path)
    request(:delete, REVIEWS_API, "#{review_path}/reply")
  end

  private

  def list(api, path, key, **query)
    items = []
    page_token = nil
    loop do
      page = request(:get, api, path, query: { **query, pageToken: page_token }.compact)
      items.concat(Array(page[key]).grep(Hash))
      page_token = page['nextPageToken'].presence
      return items if page_token.nil?
    end
  end

  def request(method, api, path, **)
    headers = { 'Authorization' => "Bearer #{access_token}", 'Content-Type' => 'application/json' }
    response = call(method, "https://#{api}/#{VERSIONS.fetch(api, 'v1')}/#{path}", headers: headers, **)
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

    # Without max_retries, Ruby sends a GET, PUT or DELETE again by itself.
    HTTParty.public_send(method, url, open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT, max_retries: 0, **)
  rescue *NETWORK_ERRORS
    raise GoogleBusiness::Error, :unreachable
  end

  def parse(body)
    parsed = JSON.parse(body.to_s)
    parsed.is_a?(Hash) ? parsed : {}
  rescue JSON::ParserError
    {}
  end
end
