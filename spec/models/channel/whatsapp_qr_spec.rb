require 'rails_helper'

RSpec.describe Channel::Whatsapp do
  include_context 'with whatsapp qr providers'

  let(:account) { create(:account) }

  describe 'QR code providers (Evolution API, Uazapi, Z-API)' do
    it 'generates the instance and webhook secrets and ignores values sent by the client' do
      configure_qr_provider('evolution')
      stub_qr_setup('evolution')

      channel = create(:channel_whatsapp, account: account, provider: 'evolution', sync_templates: false,
                                          provider_config: { 'instance' => 'someone_else', 'webhook_token' => 'x', 'webhook_secret' => 'y',
                                                             'instance_token_ciphertext' => 'z' })

      config = channel.reload.provider_config
      expect(config['instance']).to match(/\Acw_#{account.id}_\h{12}\z/)
      expect(config['webhook_token']).to match(/\A\h{48}\z/)
      expect(config['webhook_secret']).to match(/\A\h{64}\z/)
      expect(config).not_to have_key('instance_token_ciphertext')
    end

    it 'creates the Evolution API instance with its webhook and secret header after the commit' do
      channel = create_qr_channel(provider: 'evolution', account: account)
      instance = channel.provider_config['instance']

      expect(WebMock).to(have_requested(:post, qr_url('evolution', '/instance/create')).with do |request|
        body = JSON.parse(request.body)
        request.headers['Apikey'] == 'fake-evolution-global-key' && body['instanceName'] == instance && body['integration'] == 'WHATSAPP-BAILEYS'
      end)
      expect(WebMock).to(have_requested(:post, qr_url('evolution', "/webhook/set/#{instance}")).with do |request|
        webhook = JSON.parse(request.body)['webhook']
        webhook['url'] == "https://chat.example.test/webhooks/whatsapp_qr/evolution/#{channel.provider_config['webhook_token']}" &&
          webhook.dig('headers', 'X-Chatwoot-Webhook-Secret') == channel.provider_config['webhook_secret']
      end)
      expect(channel.provider_config['status']).to eq('SCAN_QR_CODE')
    end

    it 'keeps the Uazapi instance token encrypted, never in clear' do
      channel = create_qr_channel(provider: 'uazapi', account: account)

      expect(channel.provider_config['instance_token_ciphertext']).to be_present
      expect(channel.provider_config.to_json).not_to include(WhatsappQrSpecHelpers::UAZAPI_TEST_INSTANCE_TOKEN)
      expect(channel.qr_instance_token).to eq(WhatsappQrSpecHelpers::UAZAPI_TEST_INSTANCE_TOKEN)
      expect(WebMock).to have_requested(:post, qr_url('uazapi', '/webhook')).with(headers: { 'Token' => 'fake-uazapi-instance-token' })
    end

    it 'takes the Z-API instance typed on the form and stores its token encrypted' do
      channel = create_qr_channel(provider: 'zapi', account: account)

      expect(channel.provider_config['instance']).to eq(WhatsappQrSpecHelpers::ZAPI_TEST_INSTANCE)
      expect(channel.provider_config.keys).not_to include('instance_id', 'instance_token')
      expect(channel.provider_config.to_json).not_to include(WhatsappQrSpecHelpers::ZAPI_TEST_INSTANCE_TOKEN)
      expect(channel.qr_instance_token).to eq(WhatsappQrSpecHelpers::ZAPI_TEST_INSTANCE_TOKEN)
      expect(WebMock).to have_requested(:put, zapi_url('/update-every-webhooks')).with(headers: { 'Client-Token' => 'fake-zapi-client-token' })
    end

    it 'rejects a Z-API inbox without a valid instance ID and token' do
      configure_qr_provider('zapi')
      channel = build(:channel_whatsapp, account: account, provider: 'zapi', provider_config: { instance_id: 'bad id', instance_token: '' })

      expect(channel).not_to be_valid
      expect(channel.errors[:base]).to include(I18n.t('errors.whatsapp.qr.instance_invalid', provider: 'Z-API'))
    end

    it 'cannot be created while the provider is not configured in the Super Admin' do
      channel = build(:channel_whatsapp, account: account, provider: 'uazapi', provider_config: {})

      expect(channel).not_to be_valid
      expect(channel.errors[:base]).to include(I18n.t('errors.whatsapp.qr.not_configured', provider: 'Uazapi'))
    end

    it 'cannot be created while the provider is switched off' do
      configure_qr_provider('evolution', enabled: false)
      channel = build(:channel_whatsapp, account: account, provider: 'evolution', provider_config: {})

      expect(channel).not_to be_valid
    end

    it 'keeps the generated values when an update tries to change them' do
      channel = create_qr_channel(provider: 'evolution', account: account)
      original = channel.provider_config.slice('instance', 'webhook_token', 'webhook_secret')

      channel.update!(provider_config: { 'instance' => 'cw_hijack', 'webhook_token' => 'abc', 'note' => 'kept' })

      expect(channel.reload.provider_config).to include(original)
      expect(channel.provider_config['note']).to eq('kept')
    end

    it 'blocks switching an existing inbox to or from a QR provider' do
      channel = create_qr_channel(provider: 'evolution', account: account)
      channel.provider = 'whatsapp_cloud'

      expect(channel).not_to be_valid
      expect(channel.errors[:provider]).to include('cannot be changed to or from a QR code provider')
    end

    it 'is a WhatsApp Web inbox that uses the QR provider service' do
      channel = create_qr_channel(provider: 'zapi', account: account)

      expect(channel).to be_whatsapp_web
      expect(channel).not_to be_waha
      expect(channel.provider_service).to be_a(Whatsapp::Providers::QrService)
    end

    it 'still saves the inbox when the provider cannot be reached during setup' do
      configure_qr_provider('evolution')
      stub_request(:post, qr_url('evolution', '/instance/create')).to_return(status: 500, body: '{}', headers: qr_json_headers)

      channel = create(:channel_whatsapp, account: account, provider: 'evolution', provider_config: {}, sync_templates: false).reload

      expect(channel).to be_persisted
      expect(channel.provider_config['last_error']).to include('Evolution API returned HTTP 500')
    end

    it 'deletes the Evolution API instance when the channel is destroyed' do
      channel = create_qr_channel(provider: 'evolution', account: account)
      delete_request = stub_request(:delete, qr_url('evolution', "/instance/delete/#{channel.provider_config['instance']}")).to_return(qr_json({}))

      channel.destroy!

      expect(delete_request).to have_been_requested
    end

    it 'still destroys the channel when the provider cannot delete the instance' do
      channel = create_qr_channel(provider: 'uazapi', account: account)
      stub_request(:delete, qr_url('uazapi', '/instance')).to_return(status: 500, body: '{}', headers: qr_json_headers)

      expect { channel.destroy! }.to change(described_class, :count).by(-1)
    end

    it 'leaves the Z-API instance on the customer account when the channel is destroyed' do
      channel = create_qr_channel(provider: 'zapi', account: account)

      expect { channel.destroy! }.to change(described_class, :count).by(-1)
      expect(WebMock).not_to have_requested(:delete, /zapi\.test/)
    end
  end
end
