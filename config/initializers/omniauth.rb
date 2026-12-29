# OmniAuth configuration
# Sets the full host URL for callbacks and proper redirect handling
OmniAuth.config.full_host = ENV.fetch('FRONTEND_URL', 'http://localhost:3000')

Rails.application.config.middleware.use OmniAuth::Builder do
  provider :google_oauth2, nil, nil, {
    setup: ->(env) { Google::SignIn.setup(env) },
    provider_ignores_state: true
  }
end
