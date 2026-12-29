require 'rails_helper'

RSpec.describe Google::SignIn do
  before do
    GlobalConfig.clear_cache
    create(:installation_config, name: 'GOOGLE_OAUTH_CLIENT_ID', value: 'saved-id')
    create(:installation_config, name: 'GOOGLE_OAUTH_CLIENT_SECRET', value: 'saved-secret')
  end

  it 'gives the sign-in what is saved in Super Admin and the address of the button' do
    strategy = OmniAuth::Strategies::GoogleOauth2.new(nil)

    with_modified_env FRONTEND_URL: 'https://chat.example.test', GOOGLE_OAUTH_CALLBACK_URL: nil do
      described_class.setup('omniauth.strategy' => strategy)
      expect(strategy.options[:redirect_uri]).to eq('https://chat.example.test/omniauth/google_oauth2/callback')
    end
    expect(strategy.client.id).to eq('saved-id')
    expect(strategy.client.secret).to eq('saved-secret')
  end

  it 'keeps the address set on the server when there is one' do
    with_modified_env GOOGLE_OAUTH_CALLBACK_URL: 'https://other.example.test/back' do
      expect(described_class.callback_url).to eq('https://other.example.test/back')
    end
  end

  it 'gives the page the client ID only with both parts of the app' do
    expect(described_class.page_client_id).to eq('saved-id')

    InstallationConfig.find_by(name: 'GOOGLE_OAUTH_CLIENT_SECRET').update!(value: '')
    with_modified_env GOOGLE_OAUTH_CLIENT_SECRET: nil do
      expect(described_class.page_client_id).to be_nil
    end
  end

  it 'uses the variables of the server while the settings are blank' do
    InstallationConfig.where(name: %w[GOOGLE_OAUTH_CLIENT_ID GOOGLE_OAUTH_CLIENT_SECRET]).find_each { |config| config.update!(value: '') }
    strategy = OmniAuth::Strategies::GoogleOauth2.new(nil)

    with_modified_env GOOGLE_OAUTH_CLIENT_ID: 'env-id', GOOGLE_OAUTH_CLIENT_SECRET: 'env-secret' do
      described_class.setup('omniauth.strategy' => strategy)
      expect(described_class.page_client_id).to eq('env-id')
    end
    expect(strategy.client.id).to eq('env-id')
    expect(strategy.client.secret).to eq('env-secret')
  end
end
