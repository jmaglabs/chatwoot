require 'rails_helper'

RSpec.describe 'Super Admin WhatsApp providers page', type: :request do
  let(:super_admin) { create(:super_admin) }
  let(:hub_path) { super_admin_whatsapp_providers_path }

  before do |example|
    GlobalConfig.clear_cache
    sign_in(super_admin, scope: :super_admin) unless example.metadata[:signed_out]
  end

  after { GlobalConfig.clear_cache }

  def page
    Nokogiri::HTML(response.body)
  end

  def provider_card(key)
    page.at_css("[data-whatsapp-provider='#{key}']")
  end

  describe 'GET /super_admin/settings/whatsapp' do
    it 'links the official (Meta) and WAHA cards to their existing settings pages' do
      get hub_path

      expect(response).to have_http_status(:success)
      expect(provider_card('meta')['href']).to eq(super_admin_app_config_path(config: 'whatsapp_embedded'))
      expect(provider_card('meta').text).to include(I18n.t('super_admin.whatsapp_providers.providers.meta.name'))
      expect(provider_card('waha')['href']).to eq(super_admin_app_config_path(config: 'waha'))
    end

    it 'links Evolution API, Z-API and Uazapi to their own settings pages, no longer as coming soon' do
      get hub_path

      { 'evolution_api' => 'evolution', 'z_api' => 'zapi', 'uazapi' => 'uazapi' }.each do |key, provider|
        card = provider_card(key)
        expect(card.name).to eq('a')
        expect(card['href']).to eq(super_admin_whatsapp_qr_settings_path(provider))
        expect(card.text).to include(I18n.t("super_admin.whatsapp_providers.providers.#{key}.name"),
                                     I18n.t('super_admin.whatsapp_providers.not_configured'))
        expect(card.text).not_to include(I18n.t('super_admin.whatsapp_providers.coming_soon'))
      end
    end

    it 'tells which providers are configured' do
      create(:installation_config, name: 'WAHA_ENABLED', value: true)
      create(:installation_config, name: 'WAHA_API_URL', value: 'https://waha.example.test')
      create(:installation_config, name: 'WAHA_API_KEY', value: 'fake-key')

      get hub_path

      expect(provider_card('waha').text).to include(I18n.t('super_admin.whatsapp_providers.configured'))
      expect(provider_card('meta').text).to include(I18n.t('super_admin.whatsapp_providers.not_configured'))
    end

    it 'shows the official (Meta) card as configured only with app id, app secret and configuration id' do
      create(:installation_config, name: 'WHATSAPP_APP_ID', value: 'fake-app-id')
      create(:installation_config, name: 'WHATSAPP_CONFIGURATION_ID', value: 'fake-configuration-id')

      get hub_path
      expect(provider_card('meta').text).to include(I18n.t('super_admin.whatsapp_providers.not_configured'))

      create(:installation_config, name: 'WHATSAPP_APP_SECRET', value: 'fake-app-secret')
      GlobalConfig.clear_cache

      get hub_path
      expect(provider_card('meta').text).to include(I18n.t('super_admin.whatsapp_providers.configured'))
      expect(provider_card('meta').text).not_to include(I18n.t('super_admin.whatsapp_providers.not_configured'))
      expect(response.body).not_to include('fake-app-secret')
    end

    it 'never shows the saved WAHA key' do
      create(:installation_config, name: 'WAHA_API_KEY', value: 'saved-secret-key-123')

      get hub_path

      expect(response.body).not_to include('saved-secret-key-123')
    end

    it 'needs a signed in super admin', :signed_out do
      get hub_path

      expect(response).to have_http_status(:redirect)
    end
  end

  describe 'settings navigation' do
    it 'shows WhatsApp instead of WAHA in the sidebar, active on the providers page' do
      get hub_path

      item = page.css('a').find { |link| link['href'] == hub_path && link.text.strip == I18n.t('super_admin.whatsapp_providers.title') }
      expect(item).to be_present
      expect(page.css('a').map { |link| link.text.strip }).not_to include('WAHA')
    end

    it 'sends the WAHA and Official WhatsApp cards and links of the overview to the providers page' do
      get super_admin_settings_path

      expect(response.body).to include(hub_path)
      expect(response.body).not_to include(super_admin_app_config_path(config: 'waha'))
      expect(response.body).not_to include(super_admin_app_config_path(config: 'whatsapp_embedded'))
    end

    it 'lists Official WhatsApp only inside WhatsApp, not again under Integrations in the sidebar' do
      get super_admin_app_config_path(config: 'email')

      labels = page.css('a').map { |link| link.text.strip }
      expect(labels).to include(I18n.t('super_admin.whatsapp_providers.title'))
      expect(labels).not_to include('Official WhatsApp')
      expect(labels).to include('Slack')
    end

    it 'shows a single WhatsApp card in the overview, without WAHA or Official WhatsApp cards' do
      get super_admin_settings_path

      cards = page.css('a[data-filter-item]').map { |card| card.at_css('.text-heading-3')&.text&.strip }
      expect(cards.count(I18n.t('super_admin.whatsapp_providers.title'))).to eq(1)
      expect(cards).not_to include('WAHA', 'Official WhatsApp')
      expect(page.css("a[href='#{hub_path}'][data-filter-item]").size).to eq(1)
    end

    it 'keeps the old Official WhatsApp page working, with its fields, and WhatsApp active in the sidebar' do
      create(:installation_config, name: 'WHATSAPP_APP_ID', value: 'fake-app-id-123')

      get super_admin_app_config_path(config: 'whatsapp_embedded')

      expect(response).to have_http_status(:success)
      %w[WHATSAPP_APP_ID WHATSAPP_APP_SECRET WHATSAPP_CONFIGURATION_ID WHATSAPP_API_VERSION].each do |key|
        expect(response.body).to include("app_config[#{key}]")
      end
      expect(response.body).to include('fake-app-id-123')
      active = page.css('a[aria-current="page"]').map { |link| link.text.strip }
      expect(active).to include(I18n.t('super_admin.whatsapp_providers.title'))
      expect(page.css('a').map { |link| link.text.strip }).not_to include('Official WhatsApp')
    end

    it 'keeps the other settings pages linked directly' do
      get super_admin_settings_path

      expect(response.body).to include(super_admin_app_config_path(config: 'email'))
    end

    it 'gives the WAHA and Official WhatsApp pages a link back to the providers page' do
      %w[waha whatsapp_embedded].each do |config|
        get super_admin_app_config_path(config: config)

        expect(response).to have_http_status(:success)
        back = page.css('a').find { |link| link['href'] == hub_path && link.at_css('.i-lucide-arrow-left') }
        expect(back).to be_present
      end
    end

    it 'leaves other settings pages without that link' do
      get super_admin_app_config_path(config: 'email')

      expect(page.css('a').select { |link| link['href'] == hub_path && link.at_css('.i-lucide-arrow-left') }).to be_empty
    end
  end
end
