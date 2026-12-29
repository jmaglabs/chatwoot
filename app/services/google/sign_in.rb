# The "Sign in with Google" button of the login page. Uses the Google app of
# Super Admin > Google, like the Gmail inboxes, Google Ads and Google Business.
class Google::SignIn
  CALLBACK_PATH = '/omniauth/google_oauth2/callback'.freeze

  def self.client_id
    GlobalConfigService.load('GOOGLE_OAUTH_CLIENT_ID', nil)
  end

  def self.callback_url
    ENV.fetch('GOOGLE_OAUTH_CALLBACK_URL', nil).presence || "#{ENV.fetch('FRONTEND_URL', 'http://localhost:3000')}#{CALLBACK_PATH}"
  end

  # Read on each sign-in, so what is saved in Super Admin counts without a restart.
  def self.setup(env)
    options = env['omniauth.strategy'].options
    options[:client_id] = client_id
    options[:client_secret] = GlobalConfigService.load('GOOGLE_OAUTH_CLIENT_SECRET', nil)
    # Google only accepts the address the button was opened with.
    options[:redirect_uri] = callback_url
  end
end
