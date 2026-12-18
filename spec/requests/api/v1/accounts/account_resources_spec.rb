require 'rails_helper'

RSpec.describe 'Account resources (Super Admin > Recursos) on the account API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:base) { "/api/v1/accounts/#{account.id}" }
  # A fresh hash per request: Rails turns a JSON GET into a POST with X-Http-Method-Override
  # written into the headers hash it gets, which would leak into the next request.
  let(:auth_token) { admin.create_new_auth_token }

  def auth_headers = auth_token.dup

  def expect_refused(name)
    expect(response).to have_http_status(:forbidden), "#{name}: expected 403, got #{response.status}"
    expect(response.parsed_body).to include('code' => 'module_disabled',
                                            'error' => "The #{AccountModules.label(name, locale: :en)} module is not enabled for this account.")
  end

  describe 'creating an inbox' do
    let(:channels) do
      {
        'channel_api' => { type: 'api' },
        'channel_website' => { type: 'web_widget', website_url: 'https://exemplo.test' },
        'channel_email' => { type: 'email', email: 'contato@exemplo.test' },
        'channel_telegram' => { type: 'telegram', bot_token: 'ficticio' },
        'channel_line' => { type: 'line', line_channel_id: '1', line_channel_secret: 'x', line_channel_token: 'y' },
        'channel_sms' => { type: 'sms', phone_number: '+5511999990000' },
        'channel_whatsapp_cloud' => { type: 'whatsapp', provider: 'whatsapp_cloud', phone_number: '+5511999990001' },
        'channel_whatsapp_waha' => { type: 'whatsapp', provider: 'waha', phone_number: '+5511999990002' },
        'channel_twilio' => { type: 'twilio_voice', phone_number: '+5511999990003' }
      }
    end

    it 'refuses each channel and WhatsApp provider with 403 while its resource is off' do
      channels.each do |name, channel|
        account.disable_features!(name)

        expect do
          post "#{base}/inboxes", params: { name: 'Caixa fictícia', channel: channel }, headers: auth_headers, as: :json
        end.not_to change(Inbox, :count)
        expect_refused(name)

        account.enable_features!(name)
      end
    end

    it 'does not let one WhatsApp provider off block the others' do
      account.disable_features!('channel_whatsapp_waha')

      post "#{base}/inboxes", params: { name: 'API', channel: { type: 'api' } }, headers: auth_headers, as: :json
      expect(response).to have_http_status(:ok)

      post "#{base}/inboxes", params: { name: 'WAHA', channel: { type: 'whatsapp', provider: 'waha', phone_number: '+5511999990002' } },
                              headers: auth_headers, as: :json
      expect_refused('channel_whatsapp_waha')
    end

    it 'creates the inbox again once the resource is back on' do
      account.disable_features!('channel_api')
      post "#{base}/inboxes", params: { name: 'API', channel: { type: 'api' } }, headers: auth_headers, as: :json
      expect_refused('channel_api')

      account.enable_features!('channel_api')
      post "#{base}/inboxes", params: { name: 'API', channel: { type: 'api' } }, headers: auth_headers, as: :json
      expect(response).to have_http_status(:ok)
      expect(account.inboxes.reload.pluck(:name)).to include('API')
    end

    it 'answers 422, not 500, when the channel is text or missing' do
      [{ name: 'Texto', channel: 'api' }, { name: 'Sem canal' }].each do |params|
        expect do
          post "#{base}/inboxes", params: params, headers: auth_headers, as: :json
        end.not_to change(Inbox, :count)
        expect(response).to have_http_status(:unprocessable_entity)
      end
    end
  end

  describe 'an inbox that already exists' do
    let!(:inbox) { create(:inbox, account: account, channel: create(:channel_api, account: account), name: 'Caixa API') }

    it 'keeps working with its channel off: listing, reading, updating and receiving messages' do
      account.disable_features!('channel_api')
      create(:conversation, account: account, inbox: inbox)

      get "#{base}/inboxes", headers: auth_headers, as: :json
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['payload'].pluck('id')).to include(inbox.id)

      get "#{base}/inboxes/#{inbox.id}", headers: auth_headers, as: :json
      expect(response).to have_http_status(:ok)

      patch "#{base}/inboxes/#{inbox.id}", params: { name: 'Caixa API renomeada' }, headers: auth_headers, as: :json
      expect(response).to have_http_status(:ok)
      expect(inbox.reload.name).to eq('Caixa API renomeada')

      get "#{base}/conversations", headers: auth_headers, as: :json
      expect(response).to have_http_status(:ok)
    end
  end

  describe 'the other endpoints of each resource' do
    let(:conversation) { create(:conversation, account: account) }

    let(:requests) do
      {
        'channel_twilio' => [:post, 'channels/twilio_channel', { twilio_channel: { name: 'x' } }],
        'channel_whatsapp_embedded' => [:post, 'whatsapp/authorization', { code: 'ficticio' }],
        'channel_whatsapp_cloud' => [:post, 'whatsapp/manual/preview', { access_token: 'ficticio' }],
        'webmail' => [:get, 'webmail/accounts', {}],
        'external_contact_lookup' => [:get, 'integrations/external_contact_lookup', {}],
        'whatsapp_outbound_calls' => [:post, 'whatsapp_voice_calls', { conversation_id: conversation.display_id }],
        'crm_campaigns' => [:get, 'crm/campaigns', {}],
        'api_and_webhooks' => [:get, 'webhooks', {}],
        'data_import' => [:get, 'data_imports', {}],
        'campaigns' => [:get, 'campaigns', {}],
        'channel_facebook' => [:post, 'callbacks/register_facebook_page', { user_access_token: 'x', page_access_token: 'y', page_id: '1' }]
      }
    end

    it 'refuses each one with 403 while its resource is off' do
      requests.each do |name, (verb, path, params)|
        account.disable_features!(name)

        public_send(verb, "#{base}/#{path}", params: params, headers: auth_headers, as: :json)
        expect_refused(name)

        account.enable_features!(name)
      end
    end

    it 'answers the read endpoints again once the resource is on' do
      %w[webmail crm_campaigns api_and_webhooks data_import campaigns].each do |name|
        _verb, path, = requests.fetch(name)
        get "#{base}/#{path}", headers: auth_headers, as: :json

        expect(response).not_to have_http_status(:forbidden), "#{name} should answer while on"
      end
    end

    it 'refuses the contacts import but keeps the contact list while data_import is off' do
      account.disable_features!('data_import')

      post "#{base}/contacts/import", headers: auth_headers
      expect_refused('data_import')

      get "#{base}/contacts", headers: auth_headers, as: :json
      expect(response).to have_http_status(:ok)
    end

    it 'keeps the call history while only the outbound calls are off' do
      account.disable_features!('whatsapp_outbound_calls')

      get "#{base}/whatsapp_voice_calls", headers: auth_headers, as: :json
      expect(response).to have_http_status(:ok)
    end
  end

  describe 'accounts' do
    it 'get every new resource on, also when the installation defaults predate them, and the payload lists them' do
      resources_list = %w[channel_whatsapp_cloud channel_whatsapp_waha channel_whatsapp_embedded webmail channel_telegram channel_line
                          channel_sms channel_api channel_twilio whatsapp_outbound_calls crm_campaigns inbox_hub external_contact_lookup]
      old_defaults = Featurable::FEATURE_LIST.reject { |feature| resources_list.include?(feature['name']) }
      InstallationConfig.find_or_initialize_by(name: 'ACCOUNT_LEVEL_FEATURE_DEFAULTS').update!(value: old_defaults, locked: true)
      ConfigLoader.new.process({ reconcile_only_new: true })

      fresh = Account.create!(name: 'Conta nova')
      resources = resources_list

      expect(resources.map { |name| fresh.feature_enabled?(name) }).to all(be(true))

      get base, headers: auth_headers, as: :json
      expect(response.parsed_body['features']).to include(resources.index_with(true))
    end

    it 'drop a resource from the payload features while it is off' do
      account.disable_features!('inbox_hub')

      get base, headers: auth_headers, as: :json
      expect(response.parsed_body['features']).not_to have_key('inbox_hub')
    end
  end
end
