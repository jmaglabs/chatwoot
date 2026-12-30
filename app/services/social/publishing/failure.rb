# Why a post did not go out, in one of the KINDS the team reads about (social.publications.failures in config/locales).
# https://developers.facebook.com/docs/instagram-platform/instagram-graph-api/reference/error-codes
class Social::Publishing::Failure < StandardError
  TRANSIENT = %w[temporary busy media_fetch].freeze
  KINDS = %w[disconnected permission blocked daily_limit mention caption photo_refused video_refused duplicate slow file_missing late module_off
             unconfirmed unknown google_refused google_denied google_rejected google_closed].concat(TRANSIENT).freeze

  SUBCODES = {
    'mention' => [2_207_018, 2_207_040],
    'blocked' => [2_207_050, 2_207_051],
    'daily_limit' => [2_207_042],
    'photo_refused' => [2_207_004, 2_207_005, 2_207_009],
    'video_refused' => [2_207_026],
    'media_fetch' => [2_207_052],
    'caption' => [2_207_010],
    'temporary' => [2_207_001, 2_207_003, 2_207_006, 2_207_008, 2_207_020, 2_207_027, 2_207_032, 2_207_053]
  }.flat_map { |kind, codes| codes.product([kind]) }.to_h.freeze
  CODES = {
    'temporary' => [1, 2, 9007],
    'daily_limit' => [9],
    'blocked' => [368],
    'duplicate' => [506],
    'media_fetch' => [389, 9004],
    'photo_refused' => [324, *36_000..36_003],
    'caption' => [36_004],
    'video_refused' => [352, *1_363_019..1_363_130]
  }.flat_map { |kind, codes| codes.product([kind]) }.to_h.freeze
  ANSWERS = { no_answer: 'temporary', disconnected: 'disconnected', permission: 'permission', rate_limited: 'busy' }.freeze

  # GoogleBusiness::Error#reason.
  GOOGLE = {
    'disconnected' => %i[token_required profiles_unchecked token_refused permission_missing],
    'temporary' => %i[unreachable too_slow],
    'busy' => %i[limit],
    'google_refused' => %i[post_refused],
    'google_denied' => %i[posts_denied post_gone],
    'google_closed' => %i[project_not_approved api_disabled oauth_app_refused access_denied]
  }.flat_map { |kind, reasons| reasons.product([kind]) }.to_h.freeze

  attr_reader :kind, :detail

  def self.from(error)
    return from_google(error) if error.is_a?(GoogleBusiness::Error)

    kind = SUBCODES[error.subcode] || CODES[error.code] || ANSWERS[error.kind] || ('temporary' if error.http_status.to_i >= 500) || 'unknown'
    new(kind, [error.kind, error.http_status, error.code, error.subcode, error.detail].compact.join(' '))
  end

  def self.from_google(error)
    new(GOOGLE.fetch(error.reason, 'unknown'), [error.reason, error.detail].compact.join(' '))
  end

  # The network says what went wrong with a file inside a text: "Error: Media upload has failed with error code 2207026".
  def self.from_status(text, fallback)
    new(SUBCODES[text.to_s[/\b2207\d{3}\b/].to_i] || fallback, text)
  end

  # Whether the post may have gone out although the call failed.
  def self.uncertain?(error)
    return error.reason == :unreachable if error.is_a?(GoogleBusiness::Error)

    error.kind == :no_answer || error.http_status.to_i >= 500 || [1, 2].include?(error.code)
  end

  def initialize(kind, detail = nil)
    @kind = kind
    @detail = detail.to_s.truncate(500).presence
    super(kind)
  end

  def transient?
    TRANSIENT.include?(kind)
  end
end
