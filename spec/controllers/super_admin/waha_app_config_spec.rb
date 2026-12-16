require 'rails_helper'

RSpec.describe 'Super Admin WAHA settings', type: :request do
  let(:super_admin) { create(:super_admin) }

  before do
    GlobalConfig.clear_cache
    sign_in(super_admin, scope: :super_admin)
  end

  after { GlobalConfig.clear_cache }

  def saved_value(name)
    InstallationConfig.find_by(name: name)&.value
  end

  describe 'GET /super_admin/app_config?config=waha' do
    it 'shows the WAHA fields without the saved API key' do
      create(:installation_config, name: 'WAHA_API_URL', value: 'https://waha.example.test')
      create(:installation_config, name: 'WAHA_API_KEY', value: 'saved-secret-key-123')

      get '/super_admin/app_config?config=waha'

      expect(response).to have_http_status(:success)
      expect(response.body).to include('app_config[WAHA_ENABLED]', 'app_config[WAHA_API_URL]', 'app_config[WAHA_API_KEY]')
      expect(response.body).to include('https://waha.example.test', I18n.t('super_admin.waha.test_connection'))
      expect(response.body).not_to include('saved-secret-key-123')
    end

    it 'is reached from the WhatsApp page of the channels settings' do
      get '/super_admin/app_config?config=waha'

      expect(response.body).to include(super_admin_whatsapp_providers_path)
    end
  end

  describe 'POST /super_admin/app_config?config=waha' do
    it 'saves the settings' do
      post '/super_admin/app_config?config=waha',
           params: { app_config: { WAHA_ENABLED: 'true', WAHA_API_URL: 'https://waha.example.test', WAHA_API_KEY: 'new-key' } }

      expect(response).to redirect_to(super_admin_app_config_path(config: 'waha'))
      expect(saved_value('WAHA_API_URL')).to eq('https://waha.example.test')
      expect(saved_value('WAHA_API_KEY')).to eq('new-key')
    end

    it 'keeps the saved key when the field is left blank' do
      create(:installation_config, name: 'WAHA_API_KEY', value: 'saved-secret-key-123')

      post '/super_admin/app_config?config=waha', params: { app_config: { WAHA_API_URL: 'https://waha2.example.test', WAHA_API_KEY: '' } }

      expect(saved_value('WAHA_API_KEY')).to eq('saved-secret-key-123')
      expect(saved_value('WAHA_API_URL')).to eq('https://waha2.example.test')
    end

    it 'does not save keys of other pages' do
      post '/super_admin/app_config?config=waha', params: { app_config: { FB_APP_SECRET: 'nope' } }

      expect(saved_value('FB_APP_SECRET')).to be_nil
    end
  end

  describe 'POST /super_admin/app_config/test_waha' do
    it 'reports the WAHA version using the saved key when the field is blank' do
      create(:installation_config, name: 'WAHA_API_KEY', value: 'saved-secret-key-123')
      version = stub_request(:get, 'https://waha.example.test/api/server/version')
                .with(headers: { 'X-Api-Key' => 'saved-secret-key-123' })
                .to_return(status: 200, body: { version: '2026.11.1', engine: 'NOWEB', tier: 'CORE' }.to_json,
                           headers: { 'Content-Type' => 'application/json' })

      post '/super_admin/app_config/test_waha', params: { app_config: { WAHA_API_URL: 'https://waha.example.test', WAHA_API_KEY: '' } }

      expect(version).to have_been_requested
      expect(response).to redirect_to(super_admin_app_config_path(config: 'waha'))
      expect(flash[:notice]).to eq(I18n.t('super_admin.waha.test_success', details: '2026.11.1 · NOWEB · CORE'))
      expect(saved_value('WAHA_API_URL')).to be_nil
    end

    it 'shows the error without saving anything' do
      stub_request(:get, 'https://waha.example.test/api/server/version')
        .to_return(status: 401, body: { message: 'Unauthorized' }.to_json, headers: { 'Content-Type' => 'application/json' })

      post '/super_admin/app_config/test_waha', params: { app_config: { WAHA_API_URL: 'https://waha.example.test', WAHA_API_KEY: 'wrong-key' } }

      expect(flash[:alert]).to eq(I18n.t('super_admin.waha.test_failure', error: 'WAHA returned HTTP 401: Unauthorized'))
      expect(flash[:alert]).not_to include('wrong-key')
      expect(saved_value('WAHA_API_KEY')).to be_nil
    end

    it 'escapes HTML sent back by the tested server' do
      stub_request(:get, 'https://waha.example.test/api/server/version')
        .to_return(status: 500, body: { message: '<img src=x onerror=alert(1)>' }.to_json, headers: { 'Content-Type' => 'application/json' })

      post '/super_admin/app_config/test_waha', params: { app_config: { WAHA_API_URL: 'https://waha.example.test', WAHA_API_KEY: 'any-key' } }

      expect(flash[:alert]).to include('&lt;img src=x onerror=alert(1)&gt;')
      expect(flash[:alert]).not_to include('<img')
    end

    it 'escapes the version details shown on success' do
      stub_request(:get, 'https://waha.example.test/api/server/version')
        .to_return(status: 200, body: { version: '<b>1</b>' }.to_json, headers: { 'Content-Type' => 'application/json' })

      post '/super_admin/app_config/test_waha', params: { app_config: { WAHA_API_URL: 'https://waha.example.test', WAHA_API_KEY: 'any-key' } }

      expect(flash[:notice]).to include('&lt;b&gt;1&lt;/b&gt;')
    end

    it 'asks for the settings when they are missing' do
      post '/super_admin/app_config/test_waha', params: { app_config: { WAHA_API_URL: '' } }

      expect(flash[:alert]).to eq(I18n.t('super_admin.waha.test_failure', error: 'WAHA is not configured'))
    end
  end
end
