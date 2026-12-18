# The Google page that asks an administrator to let this installation read their
# Google Ads, and the exchange of its answer for a refresh token. Uses the same
# Google app as the Gmail inboxes (Super Admin > Google), with its own address
# and only the Google Ads permission.
class Crm::AdSpend::GoogleLogin
  include GoogleConcern

  # Google has no read-only permission for Google Ads.
  SCOPE = 'https://www.googleapis.com/auth/adwords'.freeze
  VALID_FOR = 15.minutes
  # Ties the answer to the browser that asked.
  COOKIE = :google_ads_login
  # Google answered without what is needed to read the ads later.
  Incomplete = Class.new(StandardError)

  def self.callback_url
    "#{ENV.fetch('FRONTEND_URL', 'http://localhost:3000')}/google_ads/callback"
  end

  def configured?
    %w[GOOGLE_OAUTH_CLIENT_ID GOOGLE_OAUTH_CLIENT_SECRET].all? { |key| GlobalConfigService.load(key, nil).present? }
  end

  def url(account:, user:, nonce:)
    state = verifier.generate({ account_id: account.id, user_id: user.id, nonce: nonce }, expires_in: VALID_FOR)
    google_client.auth_code.authorize_url(
      redirect_uri: self.class.callback_url, scope: SCOPE, response_type: 'code', access_type: 'offline',
      prompt: 'consent', # without it Google gives the refresh token only the first time
      state: state
    )
  end

  # { account_id:, user_id:, nonce: }, or nil when it is not ours or is too old.
  def read_state(state)
    verifier.verified(state.to_s)&.symbolize_keys
  end

  def refresh_token(code)
    token = google_client.auth_code.get_token(code, redirect_uri: self.class.callback_url)
    # The person can leave the permission box empty on the Google page.
    raise Incomplete, 'permission not given' unless token.params['scope'].to_s.split.include?(SCOPE)

    token.refresh_token.presence || raise(Incomplete, 'no refresh token')
  end

  private

  def verifier
    Rails.application.message_verifier('google_ads_login')
  end
end
