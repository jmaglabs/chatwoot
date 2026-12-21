require 'rails_helper'

RSpec.describe 'WhatsApp QR provider sessions API', type: :request do
  include_context 'with whatsapp qr providers'

  let(:account) { create(:account) }
  let(:administrator) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }

  def session_path(inbox, action = 'session')
    "/api/v1/accounts/#{account.id}/whatsapp/waha/#{inbox.id}/#{action}"
  end

  describe 'connection screen' do
    let!(:channel) { create_qr_channel(provider: 'uazapi', account: account) }
    let(:inbox) { channel.inbox }

    it 'returns the state with the QR code to an administrator' do
      stub_request(:get, qr_url('uazapi', '/instance/status'))
        .to_return(qr_json({ instance: { status: 'connecting', qrcode: 'data:image/png;base64,UVI=' } }))

      get session_path(inbox), headers: administrator.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include('status' => 'SCAN_QR_CODE', 'connected' => false, 'qr_code' => 'data:image/png;base64,UVI=')
    end

    it 'does not let agents manage the connection' do
      get session_path(inbox), headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
    end

    it 'asks for a new QR code' do
      stub_request(:get, qr_url('uazapi', '/instance/status')).to_return(qr_json({ instance: { status: 'disconnected' } }))
      WebMock.reset_executed_requests!

      post session_path(inbox, 'reconnect'), headers: administrator.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(WebMock).to have_requested(:post, qr_url('uazapi', '/instance/connect'))
    end

    it 'logs the phone out' do
      logout = stub_request(:post, qr_url('uazapi', '/instance/disconnect')).to_return(qr_json({}))
      stub_request(:get, qr_url('uazapi', '/instance/status')).to_return(qr_json({ instance: { status: 'disconnected' } }))

      post session_path(inbox, 'disconnect'), headers: administrator.create_new_auth_token, as: :json

      expect(logout).to have_been_requested
      expect(response.parsed_body['status']).to eq('STOPPED')
    end

    it 'returns the provider error as unprocessable' do
      stub_request(:get, qr_url('uazapi', '/instance/status')).to_return(qr_json({ error: 'boom' }, status: 500))

      get session_path(inbox), headers: administrator.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['message']).to eq('Uazapi returned HTTP 500: boom')
    end

    it 'gives a clear message when the Super Admin key of Evolution API is gone' do
      evolution = create_qr_channel(provider: 'evolution', account: account, phone_number: '+5511966665555')
      InstallationConfig.find_by(name: 'WHATSAPP_QR_EVOLUTION').update!(value: { 'enabled' => false, 'api_url' => 'https://evolution.test' })

      get session_path(evolution.inbox), headers: administrator.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['message']).to eq(I18n.t('errors.whatsapp.qr.not_configured', provider: 'Evolution API'))
    end

    it 'hides the instance token and webhook secrets in the inbox payload' do
      get "/api/v1/accounts/#{account.id}/inboxes/#{inbox.id}", headers: administrator.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      config = response.parsed_body['provider_config']
      expect(config).to include('instance' => channel.provider_config['instance'])
      expect(config.keys).not_to include('webhook_token', 'webhook_secret', 'instance_token_ciphertext')
      expect(response.body).not_to include(channel.provider_config['webhook_token'], channel.provider_config['webhook_secret'])
    end
  end

  describe 'inbox creation' do
    def create_inbox(provider, config = {})
      post "/api/v1/accounts/#{account.id}/inboxes",
           params: { name: 'WhatsApp Loja', channel: { type: 'whatsapp', provider: provider, phone_number: '+5511955554444',
                                                       provider_config: config } },
           headers: administrator.create_new_auth_token, as: :json
    end

    it 'creates an Evolution API inbox and its instance' do
      configure_qr_provider('evolution')
      stub_qr_setup('evolution')

      create_inbox('evolution', { instance: 'cw_999_hijack' })

      expect(response).to have_http_status(:ok)
      created = Inbox.find(response.parsed_body['id']).channel
      expect(created.provider_config['instance']).to start_with("cw_#{account.id}_")
      expect(WebMock).to have_requested(:post, qr_url('evolution', '/instance/create'))
    end

    it 'creates a Z-API inbox with the typed instance' do
      configure_qr_provider('zapi')
      stub_qr_setup('zapi')

      create_inbox('zapi',
                   { instance_id: WhatsappQrSpecHelpers::ZAPI_TEST_INSTANCE, instance_token: WhatsappQrSpecHelpers::ZAPI_TEST_INSTANCE_TOKEN })

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include(WhatsappQrSpecHelpers::ZAPI_TEST_INSTANCE_TOKEN)
      expect(Inbox.find(response.parsed_body['id']).channel.qr_instance_token).to eq(WhatsappQrSpecHelpers::ZAPI_TEST_INSTANCE_TOKEN)
    end

    it 'refuses a provider that is not configured in the Super Admin, with a clear message' do
      create_inbox('uazapi')

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['message']).to eq(I18n.t('errors.whatsapp.qr.not_configured', provider: 'Uazapi'))
      expect(Channel::Whatsapp.where(provider: 'uazapi')).to be_empty
    end
  end
end
