# What an error answer of the Google Ads API means for the reading
# (Crm::AdSpend::Error). Google says it in three places: the codes of its own
# error list, the status of the answer and the HTTP code.
class Crm::AdSpend::GoogleRefusal
  # Ours => the codes of Google.
  CODES = {
    project_not_approved: %w[DEVELOPER_TOKEN_NOT_APPROVED CLOUD_PROJECT_NOT_APPROVED_FOR_PRODUCTION],
    api_disabled: %w[SERVICE_DISABLED],
    token_refused: %w[OAUTH_TOKEN_REVOKED OAUTH_TOKEN_EXPIRED OAUTH_TOKEN_INVALID OAUTH_TOKEN_DISABLED GOOGLE_ACCOUNT_COOKIE_INVALID
                      GOOGLE_ACCOUNT_DELETED ACCESS_TOKEN_SCOPE_INSUFFICIENT NOT_ADS_USER],
    access_lost: %w[USER_PERMISSION_DENIED CUSTOMER_NOT_ENABLED CUSTOMER_NOT_FOUND]
  }.freeze
  # The Google Cloud project of the installation still needs something, whoever the login is.
  PROJECT = %i[project_not_approved api_disabled].freeze
  STATUSES = { 'RESOURCE_EXHAUSTED' => :limit, 'DEADLINE_EXCEEDED' => :too_much_data }.freeze
  HTTP = { 401 => :token_refused, 403 => :access_lost, 429 => :limit, 504 => :too_much_data }.freeze

  def initialize(http_code, body)
    @http_code = http_code
    @problem = body['error'].is_a?(Hash) ? body['error'] : {}
    @details = Array(@problem['details']).grep(Hash)
    @failures = @details.flat_map { |detail| Array(detail['errors']) }.grep(Hash)
  end

  def reason
    PROJECT.include?(kind) ? :not_ready : kind
  end

  # Our own text (google_ads.errors), when the one of Google does not help.
  def text_key
    kind if CODES.key?(kind)
  end

  def message
    @failures.first&.dig('message').presence || @problem['message'].presence || "HTTP #{@http_code}"
  end

  private

  def kind
    @kind ||= STATUSES[@problem['status']] || CODES.find { |_kind, known| known.intersect?(codes) }&.first || HTTP.fetch(@http_code, :unavailable)
  end

  def codes
    listed = @failures.pluck('errorCode').grep(Hash).flat_map(&:values)
    (listed + @details.pluck('reason')).compact.map(&:to_s)
  end
end
