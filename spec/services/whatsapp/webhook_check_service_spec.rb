require 'rails_helper'

RSpec.describe Whatsapp::WebhookCheckService do
  let(:channel) do
    create(:channel_whatsapp, provider: 'whatsapp_cloud', phone_number: '+5521000000001',
                              sync_templates: false, validate_provider_config: false)
  end
  let(:api_client) { instance_double(Whatsapp::FacebookApiClient) }
  let(:our_url) { 'https://chat.example.test/webhooks/whatsapp' }
  let(:activity) { Whatsapp::WebhookActivity.new(channel) }

  before do
    channel.update_column(:provider_config, channel.provider_config.merge( # rubocop:disable Rails/SkipsModelValidations
                                              'phone_number_id' => '1001', 'business_account_id' => '2002', 'app_secret' => 'fake-app-secret',
                                              'source' => 'manual'
                                            ))
    channel.reload
    Redis::Alfred.delete(format(Redis::Alfred::WHATSAPP_WEBHOOK_ACTIVITY, channel_id: channel.id))
    allow(Whatsapp::FacebookApiClient).to receive(:new).and_return(api_client)
  end

  def run(live: false)
    with_modified_env FRONTEND_URL: 'https://chat.example.test' do
      described_class.new(channel).perform(live: live)
    end
  end

  def stub_meta(callback: { 'application' => our_url }, apps: [{ 'whatsapp_business_api_data' => { 'name' => 'App QA' } }],
                fields: %w[messages smb_message_echoes])
    allow(api_client).to receive(:fetch_phone_number).and_return({ 'webhook_configuration' => callback })
    allow(api_client).to receive(:fetch_subscribed_apps).and_return({ 'data' => apps })
    allow(api_client).to receive(:fetch_token_app).and_return({ 'id' => '3003', 'name' => 'App QA' })
    allow(api_client).to receive(:fetch_app_subscriptions).and_return(
      { 'data' => [{ 'object' => 'whatsapp_business_account', 'callback_url' => our_url, 'active' => true,
                     'fields' => fields.map { |name| { 'name' => name, 'version' => 'v22.0' } } }] }
    )
  end

  def check(result, key)
    result[:checks].find { |item| item[:key] == key }
  end

  describe 'without asking Meta' do
    it 'has no events yet' do
      result = run

      expect(result).to include(state: 'no_recent_events', last_event: nil, last_failure: nil, checks: [], callback_url: our_url)
    end

    it 'works after a recent accepted webhook' do
      activity.record_accepted('messages')

      expect(run).to include(state: 'working', last_event: hash_including(field: 'messages', signed: true))
    end

    it 'shows the error when the last webhook was refused' do
      activity.record_accepted('messages')
      travel 1.minute do
        activity.record_refused('invalid_signature', 'messages')
        expect(run).to include(state: 'error', last_failure: hash_including(reason: 'invalid_signature'))
      end
    end

    it 'is working again when a webhook is accepted after the refusal' do
      activity.record_refused('invalid_signature', 'messages')
      travel 1.minute do
        activity.record_accepted('statuses')
        expect(run[:state]).to eq('working')
      end
    end

    it 'has no recent events after one day without webhooks' do
      activity.record_accepted('messages')

      travel 25.hours do
        expect(run[:state]).to eq('no_recent_events')
      end
    end
  end

  describe 'Testar agora (live)' do
    it 'passes every check when Meta points to this server and the app has the messages field' do
      stub_meta
      activity.record_accepted('messages')
      result = run(live: true)

      expect(result[:state]).to eq('working')
      expect(result[:checked_at]).to be_present
      expect(result[:checks].pluck(:key)).to eq(%w[callback waba_subscription app_secret app_fields])
      expect(result[:checks].pluck(:status).uniq).to eq(['ok'])
      expect(check(result, 'waba_subscription')[:apps]).to eq(['App QA'])
      expect(api_client).to have_received(:fetch_app_subscriptions).with('3003', 'fake-app-secret')
    end

    it 'flags a number that points to another address' do
      stub_meta(callback: { 'phone_number' => 'https://other.example.test/hook', 'application' => our_url })

      expect(check(run(live: true), 'callback')).to include(status: 'error', reason: 'other_address', level: 'phone_number')
    end

    it 'flags a WhatsApp account without subscribed app' do
      stub_meta(apps: [])

      result = run(live: true)
      expect(result[:state]).to eq('error')
      expect(check(result, 'waba_subscription')).to include(status: 'error', reason: 'not_subscribed')
    end

    it 'flags the app webhook without the messages field (Meta error #100 on setup)' do
      stub_meta(fields: %w[account_update])

      expect(check(run(live: true), 'app_fields')).to include(status: 'error', reason: 'missing_fields', missing: ['messages'])
    end

    it 'flags an app secret that is not the one of the app, without returning it' do
      stub_meta
      allow(api_client).to receive(:fetch_app_subscriptions)
        .and_raise(RuntimeError, 'App webhook subscriptions fetch failed: {"error":{"message":"Invalid OAuth access token signature.","code":190}}')

      result = run(live: true)
      expect(check(result, 'app_secret')).to include(status: 'error', reason: 'mismatch')
      expect(result.to_json).not_to include('fake-app-secret')
    end

    it 'warns when the inbox has no app secret' do
      stub_meta
      channel.update_column(:provider_config, channel.provider_config.except('app_secret')) # rubocop:disable Rails/SkipsModelValidations

      expect(check(run(live: true), 'app_secret')).to include(status: 'warning', reason: 'missing')
    end

    it 'uses the app secret of this installation for embedded signup inboxes' do
      stub_meta
      channel.update_column(:provider_config, channel.provider_config.merge('source' => 'embedded_signup')) # rubocop:disable Rails/SkipsModelValidations
      allow(GlobalConfigService).to receive(:load).and_call_original
      allow(GlobalConfigService).to receive(:load).with('WHATSAPP_APP_SECRET', nil).and_return('fake-installation-secret')

      run(live: true)
      expect(api_client).to have_received(:fetch_app_subscriptions).with('3003', 'fake-installation-secret')
    end

    it 'keeps going when Meta does not answer' do
      stub_meta
      allow(api_client).to receive(:fetch_phone_number)
        .and_raise(RuntimeError, 'Phone number fetch failed: {"error":{"message":"Temporary","code":2}}')

      expect(check(run(live: true), 'callback')).to include(status: 'unknown', reason: 'meta_error', message: 'Temporary')
    end
  end
end
