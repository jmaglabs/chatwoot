require 'rails_helper'

RSpec.describe 'Super Admin WhatsApp single webhook settings', type: :request do
  let(:super_admin) { create(:super_admin) }
  let(:token_key) { 'WHATSAPP_WEBHOOK_VERIFY_TOKEN' }

  before do
    InstallationConfig.where(name: token_key).delete_all
    GlobalConfig.clear_cache
    sign_in(super_admin, scope: :super_admin)
  end

  after { GlobalConfig.clear_cache }

  def saved_token
    InstallationConfig.find_by(name: token_key)&.value
  end

  describe 'GET /super_admin/app_config?config=whatsapp_embedded' do
    it 'shows the single URL with a copy button, the steps for Meta and the missing token warning' do
      with_modified_env FRONTEND_URL: 'https://chat.example.test' do
        get '/super_admin/app_config?config=whatsapp_embedded'
      end

      expect(response).to have_http_status(:success)
      page = Nokogiri::HTML(response.body)
      expect(page.at_css('#whatsapp-webhook-url').text).to eq('https://chat.example.test/webhooks/whatsapp')
      expect(page.at_css('[data-copy-source="whatsapp-webhook-url"]')).to be_present
      expect(response.body).to include(I18n.t('super_admin.whatsapp_webhook.steps').first)
      expect(page.at_css('[data-whatsapp-webhook-missing-token]')).to be_present
    end

    it 'shows the token as a masked field with generate and copy buttons' do
      get '/super_admin/app_config?config=whatsapp_embedded'

      page = Nokogiri::HTML(response.body)
      field = page.at_css("input#app_config_#{token_key}")
      expect(field['type']).to eq('password')
      expect(field['autocomplete']).to eq('new-password')
      expect(page.at_css("[data-generate-secret=\"app_config_#{token_key}\"]")).to be_present
      expect(page.at_css("[data-copy-input=\"app_config_#{token_key}\"]")).to be_present
      expect(page.at_css("[data-reveal=\"app_config_#{token_key}\"]")).to be_present
      expect(page.at_css("[data-generate-secret=\"app_config_#{token_key}\"]").text.strip).to eq(I18n.t('super_admin.whatsapp_webhook.generate'))
    end

    it 'is called Official WhatsApp in the heading and in the browser tab' do
      get '/super_admin/app_config?config=whatsapp_embedded'

      page = Nokogiri::HTML(response.body)
      expect(page.at_css('title').text).to include('Official WhatsApp')
      expect(page.at_css('h1').text.strip).to eq('Official WhatsApp')
      expect(page.css('a, h1, h2, h3').map(&:text).join(' ')).not_to include('WhatsApp Embedded')
    end

    it 'names exactly the webhook fields Chatwoot handles, in both languages' do
      %i[en pt_BR].each do |locale|
        message_step, notice_step = I18n.t('super_admin.whatsapp_webhook.steps', locale: locale).last(2)

        expect(message_step).to include(*Webhooks::WhatsappEventsJob::MESSAGING_ACCOUNT_FIELDS)
        expect(notice_step.scan(/[a-z]+(?:_[a-z]+)+|\bflows\b/)).to match_array(Webhooks::WhatsappAccountEventsJob::FIELDS)
      end
    end

    it 'offers to reset a saved token and warns that Meta must be reconfigured' do
      create(:installation_config, name: token_key, value: 'fake-global-verify-token-0001', locked: false)

      get '/super_admin/app_config?config=whatsapp_embedded'

      page = Nokogiri::HTML(response.body)
      expect(page.at_css("[data-generate-secret=\"app_config_#{token_key}\"]").text.strip).to eq(I18n.t('super_admin.whatsapp_webhook.reset'))
      expect(page.at_css("[data-generated-note=\"app_config_#{token_key}\"]").text).to include('Meta')
    end

    it 'drops the missing token warning once a token is saved' do
      create(:installation_config, name: token_key, value: 'fake-global-verify-token-0001', locked: false)

      get '/super_admin/app_config?config=whatsapp_embedded'

      expect(Nokogiri::HTML(response.body).at_css('[data-whatsapp-webhook-missing-token]')).to be_nil
    end
  end

  describe 'POST /super_admin/app_config?config=whatsapp_embedded' do
    it 'saves the token used by the single webhook URL' do
      post '/super_admin/app_config?config=whatsapp_embedded', params: { app_config: { token_key => 'fake-global-verify-token-0001' } }

      expect(response).to redirect_to(super_admin_app_config_path(config: 'whatsapp_embedded'))
      expect(saved_token).to eq('fake-global-verify-token-0001')
      expect(Channel::Whatsapp.global_webhook_verify_token).to eq('fake-global-verify-token-0001')
    end

    it 'makes the dashboards of WhatsApp Cloud accounts fetch the inboxes again' do
      channel = create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
      Redis::Alfred.setex("idb-cache-key-account-#{channel.account_id}-inbox", '1000000000', 1.hour)

      post '/super_admin/app_config?config=whatsapp_embedded', params: { app_config: { token_key => 'fake-global-verify-token-0001' } }

      expect(channel.account.cache_keys[:inbox].to_s).not_to eq('1000000000')
    end

    it 'refuses a short token or one with spaces and keeps the saved one' do
      create(:installation_config, name: token_key, value: 'fake-global-verify-token-0001', locked: false)

      ['short', 'has spaces in the token value'].each do |value|
        post '/super_admin/app_config?config=whatsapp_embedded', params: { app_config: { token_key => value } }

        expect(flash[:alert]).to eq(I18n.t('super_admin.whatsapp_webhook.errors.invalid_token'))
        expect(saved_token).to eq('fake-global-verify-token-0001')
      end
    end
  end
end
