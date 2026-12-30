# What an error answer of the Business Profile APIs means (GoogleBusiness::Error).
# Google says it in the reason of the details, in the status and in the HTTP code.
class GoogleBusiness::Refusal
  # The names in the library of the Google Cloud console.
  API_NAMES = {
    GoogleBusiness::Client::ACCOUNTS_API => 'My Business Account Management API',
    GoogleBusiness::Client::LOCATIONS_API => 'My Business Business Information API',
    GoogleBusiness::Client::REVIEWS_API => 'Google My Business API',
    GoogleBusiness::Client::PERFORMANCE_API => 'Business Profile Performance API'
  }.freeze
  REASONS = { 'SERVICE_DISABLED' => :api_disabled, 'ACCESS_TOKEN_SCOPE_INSUFFICIENT' => :permission_missing }.freeze
  HTTP = { 401 => :token_refused, 403 => :access_denied, 429 => :limit }.freeze
  # A profile that Google did not verify, or a review that is no longer there.
  REVIEWS_HTTP = { **HTTP, 400 => :review_refused, 403 => :reviews_denied, 404 => :review_gone }.freeze
  POSTS_HTTP = { **HTTP, 400 => :post_refused, 403 => :posts_denied, 404 => :post_gone }.freeze
  PHOTOS_HTTP = { **HTTP, 400 => :photo_refused, 403 => :photos_denied, 404 => :photo_gone }.freeze
  # The data and the numbers of one profile.
  PROFILE_HTTP = { **HTTP, 400 => :profile_refused, 403 => :profile_denied, 404 => :profile_gone }.freeze

  def initialize(http_code, body, api:, path: '')
    @http_code = http_code
    @api = api
    @path = path
    @problem = body['error'].is_a?(Hash) ? body['error'] : {}
    @details = Array(@problem['details']).grep(Hash)
  end

  def error
    GoogleBusiness::Error.new(reason, api: API_NAMES[@api], detail: @problem['message'].to_s.presence)
  end

  private

  def reason
    known = REASONS.values_at(*@details.pluck('reason')).compact.first
    return known if known
    return over_limit if @http_code == 429 || @problem['status'] == 'RESOURCE_EXHAUSTED'

    answers.fetch(@http_code, :unreachable)
  end

  def answers
    return (@path.start_with?('locations/') ? PROFILE_HTTP : HTTP) unless @api == GoogleBusiness::Client::REVIEWS_API
    return POSTS_HTTP if @path.include?('/localPosts')

    @path.include?('/media') ? PHOTOS_HTTP : REVIEWS_HTTP
  end

  # Until Google approves the project for these APIs, its limit is 0 requests per
  # minute: every request goes over it. The documentation does not say that the
  # answer has the limit, so the text of :limit also mentions the approval.
  def over_limit
    limits = @details.pluck('metadata').grep(Hash).filter_map { |metadata| metadata['quota_limit_value'] }
    limits.any? { |limit| limit.to_s == '0' } ? :project_not_approved : :limit
  end
end
