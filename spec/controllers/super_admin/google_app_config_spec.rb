require 'rails_helper'

RSpec.describe 'Super Admin Google settings', type: :request do
  let(:page) { Nokogiri::HTML(response.body) }
  let(:addresses) do
    page.css('[data-google-module]').to_h { |section| [section['data-google-module'], section.at_css('code').text] }
  end

  before do
    GlobalConfig.clear_cache
    sign_in(create(:super_admin), scope: :super_admin)
  end

  def save_config(name, value)
    InstallationConfig.where(name: name).first_or_initialize.update!(value: value, locked: false)
  end

  def open_page
    with_modified_env(FRONTEND_URL: 'https://chat.example.test') { get '/super_admin/app_config?config=google' }
  end

  it 'keeps the credentials apart and gives each module its own return address' do
    open_page

    expect(response).to have_http_status(:success)
    expect(page.css('[data-google-project] [id^="app_config_"]').pluck('id'))
      .to eq(%w[app_config_GOOGLE_OAUTH_CLIENT_ID app_config_GOOGLE_OAUTH_CLIENT_SECRET])
    expect(addresses).to eq(
      'login' => 'https://chat.example.test/omniauth/google_oauth2/callback',
      'email' => 'https://chat.example.test/google/callback',
      'ads' => 'https://chat.example.test/google_ads/callback',
      'business' => 'https://chat.example.test/google_business/callback'
    )
    expect(page.css('[data-copy-source]').pluck('data-copy-source')).to eq(page.css('[data-google-module] code').pluck('id'))
  end

  it 'shows the steps of each module' do
    open_page

    addresses.each_key do |name|
      expect(page.css("[data-google-module='#{name}'] li").map(&:text)).to eq(I18n.t("super_admin.google.modules.#{name}.steps"))
    end
  end

  it 'names the permissions and the APIs the code uses, in both languages' do
    %i[en pt_BR].each do |locale|
      steps = I18n.t('super_admin.google.modules', locale: locale).transform_values { |texts| texts[:steps].join(' ') }

      expect(steps[:email]).to include('https://mail.google.com/')
      expect(steps[:ads]).to include(Crm::AdSpend::GoogleLogin::SCOPE)
      expect(steps[:business]).to include(GoogleBusiness::Login::SCOPE, *GoogleBusiness::Refusal::API_NAMES.values)
    end
  end

  it 'says whether the login is on' do
    badge = -> { Nokogiri::HTML(response.body).at_css('[data-google-module="login"] h3 + span').text }

    open_page
    expect(badge.call).to eq(I18n.t('super_admin.google.missing'))

    save_config('GOOGLE_OAUTH_CLIENT_ID', 'the-id')
    save_config('GOOGLE_OAUTH_CLIENT_SECRET', 'the-secret')
    open_page
    expect(badge.call).to eq(I18n.t('super_admin.google.on'))

    post '/super_admin/app_config?config=google', params: { app_config: { ENABLE_GOOGLE_OAUTH_LOGIN: 'false' } }
    open_page
    expect(badge.call).to eq(I18n.t('super_admin.google.off'))
  end

  it 'saves the login switch without touching the credentials' do
    save_config('GOOGLE_OAUTH_CLIENT_ID', 'the-id')
    save_config('GOOGLE_OAUTH_CLIENT_SECRET', 'the-secret')

    post '/super_admin/app_config?config=google', params: { app_config: { ENABLE_GOOGLE_OAUTH_LOGIN: 'false' } }

    expect(response).to redirect_to(super_admin_app_config_path(config: 'google'))
    expect(GlobalConfig.get('GOOGLE_OAUTH_CLIENT_ID', 'GOOGLE_OAUTH_CLIENT_SECRET', 'ENABLE_GOOGLE_OAUTH_LOGIN')).to eq(
      'GOOGLE_OAUTH_CLIENT_ID' => 'the-id', 'GOOGLE_OAUTH_CLIENT_SECRET' => 'the-secret', 'ENABLE_GOOGLE_OAUTH_LOGIN' => false
    )
  end

  it 'stays off the other settings pages' do
    get '/super_admin/app_config?config=whatsapp_embedded'

    expect(response.body).not_to include('data-google-module')
  end
end
