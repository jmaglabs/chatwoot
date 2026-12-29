# The "Sign in with Google" button of the login page. Uses the Google app of
# Super Admin > Google, like the Gmail inboxes, Google Ads and Google Business.
class Google::SignIn
  CALLBACK_PATH = '/omniauth/google_oauth2/callback'.freeze

  # Its own switch: the app can be saved only for the inboxes, Google Ads or Google Business.
  def self.enabled?
    GlobalConfigService.load('ENABLE_GOOGLE_OAUTH_LOGIN', 'true').to_s != 'false'
  end

  # For the page: nothing while half of the app is missing, since Google would refuse it.
  def self.page_client_id
    credential('GOOGLE_OAUTH_CLIENT_ID') if credential('GOOGLE_OAUTH_CLIENT_SECRET')
  end

  def self.callback_url
    ENV.fetch('GOOGLE_OAUTH_CALLBACK_URL', nil).presence || "#{ENV.fetch('FRONTEND_URL', 'http://localhost:3000')}#{CALLBACK_PATH}"
  end

  # Read on each sign-in, so what is saved in Super Admin counts without a restart.
  def self.setup(env)
    options = env['omniauth.strategy'].options
    options[:client_id] = credential('GOOGLE_OAUTH_CLIENT_ID')
    options[:client_secret] = credential('GOOGLE_OAUTH_CLIENT_SECRET')
    # Google only accepts the address the button was opened with.
    options[:redirect_uri] = callback_url
  end

  # What is saved in Super Admin, else the server's variable. GlobalConfigService
  # does not fall back to it when the setting exists in blank, as ConfigLoader creates it.
  def self.credential(key)
    GlobalConfigService.load(key, nil).presence || ENV.fetch(key, nil).presence
  end
  private_class_method :credential
end
