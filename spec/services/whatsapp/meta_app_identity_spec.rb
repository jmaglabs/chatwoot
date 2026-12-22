require 'rails_helper'

RSpec.describe Whatsapp::MetaAppIdentity do
  let(:channel) do
    create(:channel_whatsapp, provider: 'whatsapp_cloud', phone_number: '+5521000000002',
                              sync_templates: false, validate_provider_config: false)
  end
  let(:api_client) { instance_double(Whatsapp::FacebookApiClient) }
  let(:identity) { described_class.new(channel, api_client: api_client) }
  let(:refused) { RuntimeError.new('App fetch with app token failed: {"error":{"message":"Invalid OAuth access token signature.","code":190}}') }

  before do
    channel.update_column(:provider_config, channel.provider_config.merge( # rubocop:disable Rails/SkipsModelValidations
                                              'business_account_id' => '2002', 'app_secret' => 'fake-app-secret', 'source' => 'manual'
                                            ))
    channel.reload
  end

  it 'checks the App ID format' do
    expect(described_class.valid_app_id?('1234567890')).to be(true)
    expect(described_class.valid_app_id?('12a45')).to be(false)
    expect(described_class.valid_app_id?('')).to be(false)
  end

  describe '#current' do
    it 'reads the app of the token while no App ID is saved' do
      allow(api_client).to receive(:fetch_token_app).and_return({ 'id' => '3003', 'name' => 'App QA' })

      expect(identity.current).to eq(id: '3003', name: 'App QA', source: 'token')
    end

    it 'prefers the saved App ID' do
      channel.update_column(:provider_config, channel.provider_config.merge('meta_app_id' => '4004', 'meta_app_name' => 'Salvo')) # rubocop:disable Rails/SkipsModelValidations
      allow(api_client).to receive(:fetch_token_app)

      expect(identity.current).to eq(id: '4004', name: 'Salvo', source: 'saved')
      expect(api_client).not_to have_received(:fetch_token_app)
    end

    it 'is blank when Meta does not tell the token app' do
      allow(api_client).to receive(:fetch_token_app).and_raise(RuntimeError, 'boom')

      expect(identity.current).to eq(id: nil, name: nil, source: nil)
    end
  end

  describe '#secret_check' do
    it 'matches when Meta answers with the app token' do
      allow(api_client).to receive(:fetch_app_with_secret).with('3003', 'fake-app-secret').and_return({ 'id' => '3003', 'name' => 'App QA' })

      expect(identity.secret_check('3003', 'fake-app-secret')).to eq(matches: true, name: 'App QA')
    end

    it 'does not match when Meta refuses the app token' do
      allow(api_client).to receive(:fetch_app_with_secret).and_raise(refused)

      expect(identity.secret_check('3003', 'wrong')).to eq(matches: false)
    end

    it 'is unknown when Meta is unavailable' do
      allow(api_client).to receive(:fetch_app_with_secret)
        .and_raise(RuntimeError, 'App fetch with app token failed: {"error":{"message":"Temporary","code":2}}')

      expect(identity.secret_check('3003', 'fake-app-secret')).to eq(matches: nil)
    end
  end

  it 'finds which subscribed app a secret belongs to' do
    allow(api_client).to receive(:fetch_subscribed_apps).with('2002').and_return(
      { 'data' => [{ 'whatsapp_business_api_data' => { 'id' => '3003', 'name' => 'App QA' } },
                   { 'whatsapp_business_api_data' => { 'id' => '4004', 'name' => 'Outro app' }, 'override_callback_uri' => 'https://x.test/hook' }] }
    )
    allow(api_client).to receive(:fetch_app_with_secret).with('4004', 'fake-app-secret').and_return({ 'id' => '4004', 'name' => 'Outro app' })

    apps = identity.subscribed_apps
    expect(apps.last).to eq(id: '4004', name: 'Outro app', override_url: 'https://x.test/hook')
    expect(identity.secret_owner('fake-app-secret', apps, except: '3003')).to eq(id: '4004', name: 'Outro app')
  end

  it 'uses the app of this installation for embedded signup inboxes' do
    channel.update_column(:provider_config, channel.provider_config.merge('source' => 'embedded_signup', 'meta_app_id' => '4004')) # rubocop:disable Rails/SkipsModelValidations
    allow(GlobalConfigService).to receive(:load).and_call_original
    allow(GlobalConfigService).to receive(:load).with('WHATSAPP_APP_ID', nil).and_return('5005')
    allow(GlobalConfigService).to receive(:load).with('WHATSAPP_APP_SECRET', nil).and_return('fake-installation-secret')
    allow(api_client).to receive(:fetch_subscribed_apps).and_return({ 'data' => [] })

    expect(identity.current).to include(id: '5005', source: 'installation')
    expect(identity.app_secret).to eq('fake-installation-secret')
  end
end
