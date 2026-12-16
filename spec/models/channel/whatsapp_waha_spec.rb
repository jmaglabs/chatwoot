require 'rails_helper'

RSpec.describe Channel::Whatsapp do
  describe 'WAHA provider' do
    let(:account) { create(:account) }

    it 'generates the session, webhook token and HMAC key and ignores values sent by the client' do
      stub_waha_config
      stub_waha_session_setup

      channel = create(:channel_whatsapp, account: account, provider: 'waha', sync_templates: false,
                                          provider_config: { 'session' => 'someone_else', 'webhook_token' => 'x', 'hmac_key' => 'y' })

      config = channel.reload.provider_config
      expect(config['session']).to match(/\Acw_#{account.id}_\h{12}\z/)
      expect(config['webhook_token']).to match(/\A\h{48}\z/)
      expect(config['hmac_key']).to match(/\A\h{64}\z/)
      expect(config['status']).to eq('STARTING')
    end

    it 'creates the WAHA session with its webhook after the channel is committed' do
      channel = create_waha_channel(account: account)

      expect(WebMock).to(have_requested(:post, waha_url('/api/sessions')).with do |request|
        body = JSON.parse(request.body)
        webhook = body.dig('config', 'webhooks', 0)
        body['name'] == channel.provider_config['session'] &&
          webhook['url'].end_with?("/webhooks/waha/#{channel.provider_config['webhook_token']}") &&
          webhook.dig('hmac', 'key') == channel.provider_config['hmac_key']
      end)
    end

    it 'keeps the generated keys when an update tries to change them' do
      channel = create_waha_channel(account: account)
      original = channel.provider_config.slice('session', 'webhook_token', 'hmac_key')

      channel.update!(provider_config: { 'session' => 'cw_hijack', 'webhook_token' => 'abc', 'note' => 'kept' })

      expect(channel.reload.provider_config).to include(original)
      expect(channel.provider_config['note']).to eq('kept')
    end

    it 'cannot be created while WAHA is not configured in the Super Admin' do
      stub_waha_config(enabled: false)
      channel = build(:channel_whatsapp, account: account, provider: 'waha', provider_config: {})

      expect(channel).not_to be_valid
      expect(channel.errors[:provider_config]).to include('WAHA is not configured in the Super Admin')
    end

    it 'blocks switching an existing inbox to or from WAHA' do
      channel = create_waha_channel(account: account)
      channel.provider = 'whatsapp_cloud'

      expect(channel).not_to be_valid
      expect(channel.errors[:provider]).to include('cannot be changed to or from WAHA')
    end

    it 'uses the WAHA provider service' do
      channel = create_waha_channel(account: account)

      expect(channel.provider_service).to be_a(Whatsapp::Providers::WahaService)
    end

    it 'deletes the WAHA session when the channel is destroyed' do
      channel = create_waha_channel(account: account)
      delete_request = stub_request(:delete, waha_url("/api/sessions/#{channel.provider_config['session']}")).to_return(status: 200)

      channel.destroy!

      expect(delete_request).to have_been_requested
    end

    it 'still destroys the channel when WAHA cannot delete the session' do
      channel = create_waha_channel(account: account)
      stub_request(:delete, waha_url("/api/sessions/#{channel.provider_config['session']}")).to_return(status: 500)

      expect { channel.destroy! }.to change(described_class, :count).by(-1)
    end

    it 'has no 24 hour messaging window' do
      channel = create_waha_channel(account: account)
      conversation = create(:conversation, inbox: channel.inbox, account: account)
      create(:message, conversation: conversation, account: account, inbox: channel.inbox, message_type: :incoming, created_at: 3.days.ago)

      expect(Conversations::MessageWindowService.new(conversation).can_reply?).to be true
    end
  end
end
