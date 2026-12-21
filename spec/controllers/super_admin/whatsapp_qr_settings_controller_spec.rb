require 'rails_helper'

RSpec.describe 'Super Admin WhatsApp QR provider settings', type: :request do
  include_context 'with whatsapp qr providers'

  let(:super_admin) { create(:super_admin) }

  before do |example|
    GlobalConfig.clear_cache
    sign_in(super_admin, scope: :super_admin) unless example.metadata[:signed_out]
  end

  after { GlobalConfig.clear_cache }

  def page
    Nokogiri::HTML(response.body)
  end

  def form_params(provider, **overrides)
    { whatsapp_qr: { enabled: '1', api_url: qr_url(provider), api_key: 'fake-typed-key-9876' }.merge(overrides) }
  end

  describe 'GET /super_admin/settings/whatsapp/:provider' do
    it 'shows the fields of each provider without the saved key, only its last 4 characters' do
      configure_qr_provider('evolution', api_key: 'saved-secret-evolution-key-4321')

      get super_admin_whatsapp_qr_settings_path('evolution')

      expect(response).to have_http_status(:success)
      expect(response.body).to include('whatsapp_qr[enabled]', 'whatsapp_qr[api_url]', 'whatsapp_qr[api_key]', 'https://evolution.test')
      expect(response.body).not_to include('saved-secret-evolution-key-4321')
      expect(page.at_css('#whatsapp_qr_api_key')['placeholder']).to eq(I18n.t('super_admin.whatsapp_qr.key_saved', hint: '4321'))
      expect(page.at_css('#whatsapp_qr_api_key')['value']).to be_nil
    end

    it 'opens the Uazapi and Z-API pages, with a test button only where the provider has a check' do
      get super_admin_whatsapp_qr_settings_path('uazapi')
      expect(response.body).to include(I18n.t('super_admin.whatsapp_qr.test.button'))

      get super_admin_whatsapp_qr_settings_path('zapi')
      expect(response).to have_http_status(:success)
      expect(response.body).to include('https://api.z-api.io')
      expect(response.body).not_to include(I18n.t('super_admin.whatsapp_qr.test.button'))
    end

    it 'warns when Active Record encryption is not set up' do
      allow(Whatsapp::Qr::Secret).to receive(:available?).and_return(false)

      get super_admin_whatsapp_qr_settings_path('uazapi')

      expect(page.at_css('[data-whatsapp-qr-encryption]').text).to include(I18n.t('super_admin.whatsapp_qr.errors.encryption_unavailable'))
    end

    it 'returns not found for other providers' do
      get '/super_admin/settings/whatsapp/other'

      expect(response).to have_http_status(:not_found)
    end

    it 'needs a signed in super admin', :signed_out do
      get super_admin_whatsapp_qr_settings_path('evolution')

      expect(response).to have_http_status(:redirect)
      expect(response.location).not_to include('whatsapp')
    end
  end

  describe 'PATCH /super_admin/settings/whatsapp/:provider' do
    it 'saves the settings' do
      patch super_admin_whatsapp_qr_settings_path('uazapi'), params: form_params('uazapi')

      expect(response).to redirect_to(super_admin_whatsapp_qr_settings_path('uazapi'))
      settings = Whatsapp::Qr::Settings.for('uazapi')
      expect(settings).to be_available
      expect(settings.api_key).to eq('fake-typed-key-9876')
    end

    it 'keeps the saved key when the field is left blank' do
      configure_qr_provider('evolution', api_key: 'saved-secret-evolution-key-4321')

      patch super_admin_whatsapp_qr_settings_path('evolution'), params: form_params('evolution', api_key: '')

      expect(response).to have_http_status(:redirect)
      expect(Whatsapp::Qr::Settings.for('evolution').api_key).to eq('saved-secret-evolution-key-4321')
    end

    it 'asks for the key again when the URL changes to another server' do
      configure_qr_provider('evolution', api_key: 'saved-secret-evolution-key-4321')

      patch super_admin_whatsapp_qr_settings_path('evolution'), params: form_params('evolution', api_url: 'https://other.test', api_key: '')

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include(I18n.t('super_admin.whatsapp_qr.errors.key_required'))
      expect(Whatsapp::Qr::Settings.for('evolution').api_url).to eq('https://evolution.test')
    end

    it 'shows a clear error and saves nothing without a key' do
      patch super_admin_whatsapp_qr_settings_path('zapi'), params: form_params('zapi', api_key: '')

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include(I18n.t('super_admin.whatsapp_qr.not_saved'), I18n.t('super_admin.whatsapp_qr.errors.key_required'))
      expect(InstallationConfig.find_by(name: 'WHATSAPP_QR_ZAPI')).to be_nil
    end

    it 'refuses to save a key without Active Record encryption' do
      allow(Whatsapp::Qr::Secret).to receive(:available?).and_return(false)

      patch super_admin_whatsapp_qr_settings_path('uazapi'), params: form_params('uazapi')

      expect(response).to have_http_status(:unprocessable_content)
      expect(InstallationConfig.find_by(name: 'WHATSAPP_QR_UAZAPI')).to be_nil
    end
  end

  describe 'PATCH /super_admin/settings/whatsapp/:provider/test' do
    it 'checks the typed URL and key without saving them' do
      fetch = stub_request(:get, qr_url('evolution', '/instance/fetchInstances'))
              .with(headers: { 'Apikey' => 'fake-typed-key-9876' }).to_return(qr_json([{ name: 'one' }, { name: 'two' }]))

      patch super_admin_test_whatsapp_qr_settings_path('evolution'), params: form_params('evolution')
      follow_redirect!

      expect(fetch).to have_been_requested
      expect(response.body).to include(I18n.t('super_admin.whatsapp_qr.test.instances', count: 2))
      expect(InstallationConfig.find_by(name: 'WHATSAPP_QR_EVOLUTION')).to be_nil
    end

    it 'uses the saved key when the field is blank' do
      configure_qr_provider('uazapi', api_key: 'saved-uazapi-admin-token')
      fetch = stub_request(:get, qr_url('uazapi', '/instance/all'))
              .with(headers: { 'Admintoken' => 'saved-uazapi-admin-token' }).to_return(qr_json([]))

      patch super_admin_test_whatsapp_qr_settings_path('uazapi'), params: form_params('uazapi', api_key: '')

      expect(fetch).to have_been_requested
      expect(flash[:notice]).to be_present
    end

    it 'shows the provider error, escaped' do
      stub_request(:get, qr_url('uazapi', '/instance/all')).to_return(qr_json({ error: '<b>Invalid AdminToken</b>' }, status: 401))

      patch super_admin_test_whatsapp_qr_settings_path('uazapi'), params: form_params('uazapi')

      expect(flash[:alert]).to include('Uazapi returned HTTP 401', '&lt;b&gt;Invalid AdminToken&lt;/b&gt;')
      expect(flash[:alert]).not_to include('<b>')
    end
  end

  describe 'WhatsApp providers page' do
    it 'links the Evolution API, Z-API and Uazapi cards to their settings pages' do
      configure_qr_provider('zapi')

      get super_admin_whatsapp_providers_path

      { 'evolution_api' => 'evolution', 'z_api' => 'zapi', 'uazapi' => 'uazapi' }.each do |card_key, provider|
        card = page.at_css("[data-whatsapp-provider='#{card_key}']")
        expect(card['href']).to eq(super_admin_whatsapp_qr_settings_path(provider))
        expect(card.text).not_to include(I18n.t('super_admin.whatsapp_providers.coming_soon'))
      end
      expect(page.at_css("[data-whatsapp-provider='z_api']").text).to include(I18n.t('super_admin.whatsapp_providers.configured'))
      expect(page.at_css("[data-whatsapp-provider='uazapi']").text).to include(I18n.t('super_admin.whatsapp_providers.not_configured'))
    end

    it 'keeps WhatsApp active in the sidebar on a provider page' do
      get super_admin_whatsapp_qr_settings_path('uazapi')

      active = page.css('a[aria-current="page"]').map { |link| link.text.strip }
      expect(active).to include(I18n.t('super_admin.whatsapp_providers.title'))
    end
  end
end
