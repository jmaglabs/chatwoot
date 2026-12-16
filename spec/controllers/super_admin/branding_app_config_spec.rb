require 'rails_helper'

RSpec.describe 'Super Admin custom branding settings', type: :request do
  let(:super_admin) { create(:super_admin) }
  let(:path) { '/super_admin/app_config?config=branding' }

  before { sign_in(super_admin, scope: :super_admin) }

  # O banco volta ao fim do exemplo, mas o cache do GlobalConfig fica no Redis.
  after { GlobalConfig.clear_cache }

  it 'lists the branding page among the settings' do
    get '/super_admin/settings'

    expect(response).to have_http_status(:ok)
    expect(response.body).to include(super_admin_app_config_path(config: 'branding'))
  end

  it 'shows the branding fields with the per-account hint' do
    get path

    expect(response).to have_http_status(:ok)
    expect(response.body).to include('app_config[INSTALLATION_NAME]', 'app_config[LOGO_THUMBNAIL]', 'app_config[WIDGET_BRAND_URL]')
    expect(response.body).to include('data-branding-per-account')
  end

  it 'saves the branding values and refreshes the global config' do
    post path, params: { app_config: { INSTALLATION_NAME: 'Zappyx', BRAND_NAME: 'Zappyx', LOGO: '/brand-assets/zappyx.svg',
                                       LOGO_THUMBNAIL: 'https://cdn.example.com/icon.png', BRAND_URL: 'https://example.com',
                                       ENABLE_ACCOUNT_SIGNUP: 'true' } }

    expect(response).to redirect_to(super_admin_app_config_path(config: 'branding'))
    expect(GlobalConfig.get_value('INSTALLATION_NAME')).to eq('Zappyx')
    expect(GlobalConfig.get_value('LOGO')).to eq('/brand-assets/zappyx.svg')
    expect(GlobalConfig.get_value('LOGO_THUMBNAIL')).to eq('https://cdn.example.com/icon.png')
    expect(InstallationConfig.find_by(name: 'ENABLE_ACCOUNT_SIGNUP')&.value).not_to eq('true')
  end

  it 'allows a blank brand name to hide the email footer' do
    post path, params: { app_config: { BRAND_NAME: '' } }

    expect(flash[:alert]).to be_blank
    expect(GlobalConfig.get_value('BRAND_NAME')).to eq('')
  end

  it 'rejects unsafe or malformed links without saving anything' do
    post path, params: { app_config: { INSTALLATION_NAME: 'Zappyx', LOGO: 'javascript:alert(1)', BRAND_URL: '//evil.example.com',
                                       TERMS_URL: '/terms' } }

    expect(response).to redirect_to(super_admin_app_config_path(config: 'branding'))
    expect(flash[:alert]).to include('LOGO', 'BRAND_URL', 'TERMS_URL')
    expect(InstallationConfig.find_by(name: 'INSTALLATION_NAME')&.value).not_to eq('Zappyx')
  end

  it 'requires an installation name' do
    post path, params: { app_config: { INSTALLATION_NAME: ' ' } }

    expect(flash[:alert]).to be_present
    expect(InstallationConfig.find_by(name: 'INSTALLATION_NAME')&.value).not_to eq(' ')
  end

  describe 'per-account branding toggle' do
    let(:account) { create(:account) }

    it 'shows the toggle on the account page without a paywall' do
      get "/super_admin/accounts/#{account.id}"

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(branding_super_admin_account_path(account), 'data-account-branding="shown"')
      expect(response.body).not_to include('Enterprise')
    end

    it 'hides and shows the branding of that account only' do
      other = create(:account)

      patch branding_super_admin_account_path(account), params: { disable_branding: 'true' }
      expect(response).to have_http_status(:redirect)
      expect(account.reload.feature_enabled?('disable_branding')).to be(true)
      expect(other.reload.feature_enabled?('disable_branding')).to be(false)

      patch branding_super_admin_account_path(account), params: { disable_branding: 'false' }
      expect(account.reload.feature_enabled?('disable_branding')).to be(false)
    end
  end
end
