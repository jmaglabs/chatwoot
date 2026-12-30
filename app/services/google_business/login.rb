# The Google page that asks an administrator to let this installation manage
# their Google Business profiles, and the exchange of its answer for a refresh
# token. Uses the same Google app as the Gmail inboxes and Google Ads (Super
# Admin > Google), with its own address and only this permission.
class GoogleBusiness::Login
  include GoogleConcern

  SCOPE = 'https://www.googleapis.com/auth/business.manage'.freeze
  VALID_FOR = 15.minutes
  # Ties the answer to the browser that asked.
  COOKIE = :google_business_login
  # The person left the permission box empty on the Google page.
  PermissionMissing = Class.new(StandardError)
  # Google answered without what is needed to come back later.
  Incomplete = Class.new(StandardError)

  def self.callback_url
    "#{ENV.fetch('FRONTEND_URL', 'http://localhost:3000')}/google_business/callback"
  end

  def configured?
    %w[GOOGLE_OAUTH_CLIENT_ID GOOGLE_OAUTH_CLIENT_SECRET].all? { |key| GlobalConfigService.load(key, nil).present? }
  end

  # connection_id: the login to renew, and profile_id: the page to go back to. Without them it is a new one.
  def url(account:, user:, nonce:, connection_id: nil, profile_id: nil)
    state = verifier.generate({ account_id: account.id, user_id: user.id, nonce: nonce, connection_id: connection_id, profile_id: profile_id },
                              expires_in: VALID_FOR)
    google_client.auth_code.authorize_url(
      redirect_uri: self.class.callback_url, scope: SCOPE, response_type: 'code', access_type: 'offline',
      prompt: 'consent', # without it Google gives the refresh token only the first time
      state: state
    )
  end

  # { account_id:, user_id:, nonce:, connection_id:, profile_id: }, or nil when it is not ours or is too old.
  def read_state(state)
    verifier.verified(state.to_s)&.symbolize_keys
  end

  def refresh_token(code)
    token = google_client.auth_code.get_token(code, redirect_uri: self.class.callback_url)
    raise PermissionMissing unless token.params['scope'].to_s.split.include?(SCOPE)

    token.refresh_token.presence || raise(Incomplete)
  end

  private

  def verifier
    Rails.application.message_verifier('google_business_login')
  end
end
