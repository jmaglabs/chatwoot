# Fake servers and keys of the QR providers (Evolution API, Uazapi, Z-API). Every HTTP call is
# stubbed with WebMock; nothing here is a real URL, key, instance or message.
module WhatsappQrSpecHelpers
  QR_TEST_URLS = { 'evolution' => 'https://evolution.test', 'uazapi' => 'https://uazapi.test', 'zapi' => 'https://zapi.test' }.freeze
  QR_TEST_KEYS = { 'evolution' => 'fake-evolution-global-key', 'uazapi' => 'fake-uazapi-admin-token',
                   'zapi' => 'fake-zapi-client-token' }.freeze
  UAZAPI_TEST_INSTANCE_TOKEN = 'fake-uazapi-instance-token'.freeze
  ZAPI_TEST_INSTANCE = 'FAKEINSTANCE0001'.freeze
  ZAPI_TEST_INSTANCE_TOKEN = 'FAKEINSTANCETOKEN001'.freeze
  QR_TEST_IMAGE = 'UVI='.freeze

  def qr_url(provider, path = '')
    "#{QR_TEST_URLS.fetch(provider)}#{path}"
  end

  def zapi_url(path)
    qr_url('zapi', "/instances/#{ZAPI_TEST_INSTANCE}/token/#{ZAPI_TEST_INSTANCE_TOKEN}#{path}")
  end

  def qr_json_headers
    { 'Content-Type' => 'application/json' }
  end

  def qr_json(body, status: 200)
    { status: status, body: body.to_json, headers: qr_json_headers }
  end

  # Saves the Super Admin settings of a provider the way the page does (the key goes encrypted).
  def configure_qr_provider(provider, enabled: true, api_url: QR_TEST_URLS.fetch(provider), api_key: QR_TEST_KEYS.fetch(provider))
    settings = Whatsapp::Qr::Settings.from_form(provider, enabled: enabled, api_url: api_url, api_key: api_key)
    raise "invalid test settings: #{settings.errors.full_messages}" unless settings.save

    settings
  end

  # Calls made when a new inbox of the provider is committed (Whatsapp::Qr::SessionService#ensure!).
  def stub_qr_setup(provider)
    public_send("stub_#{provider}_setup")
  end

  def stub_evolution_setup
    stub_request(:post, qr_url('evolution', '/instance/create')).to_return(qr_json({ instance: {} }, status: 201))
    stub_request(:post, %r{\Ahttps://evolution\.test/webhook/set/cw_}).to_return(qr_json({}, status: 201))
    stub_request(:get, %r{\Ahttps://evolution\.test/instance/connectionState/cw_}).to_return(qr_json({ instance: { state: 'connecting' } }))
  end

  def stub_uazapi_setup
    stub_request(:post, qr_url('uazapi', '/instance/create')).to_return(qr_json({ token: UAZAPI_TEST_INSTANCE_TOKEN }))
    stub_request(:post, qr_url('uazapi', '/webhook')).to_return(qr_json({}))
    stub_request(:post, qr_url('uazapi', '/instance/connect')).to_return(qr_json({}))
    stub_request(:get, qr_url('uazapi', '/instance/status')).to_return(qr_json({ instance: { status: 'connecting' } }))
  end

  def stub_zapi_setup
    stub_request(:put, zapi_url('/update-every-webhooks')).to_return(qr_json({ value: true }))
    stub_request(:get, zapi_url('/status')).to_return(qr_json({ connected: false }))
  end

  def create_qr_channel(provider:, account: nil, phone_number: '+5511988887777')
    configure_qr_provider(provider)
    stub_qr_setup(provider)
    config = provider == 'zapi' ? { instance_id: ZAPI_TEST_INSTANCE, instance_token: ZAPI_TEST_INSTANCE_TOKEN } : {}
    attributes = { provider: provider, provider_config: config, phone_number: phone_number, sync_templates: false }
    attributes[:account] = account if account
    create(:channel_whatsapp, **attributes).reload
  end
end

# Active Record encryption with a test key (CI has no ACTIVE_RECORD_ENCRYPTION_* keys) and a public URL.
# Whatsapp::Qr::Secret.available? is stubbed instead of Chatwoot.encryption_configured?, which other
# models read when their class loads.
RSpec.shared_context 'with whatsapp qr providers' do
  around do |example|
    test_key = ActiveRecord::Encryption::Key.new('whatsapp-qr-provider-test-key-32')
    key_provider = ActiveRecord::Encryption::KeyProvider.new([test_key])
    with_modified_env(FRONTEND_URL: 'https://chat.example.test') do
      ActiveRecord::Encryption.with_encryption_context(key_provider: key_provider) { example.run }
    end
  end

  before { allow(Whatsapp::Qr::Secret).to receive(:available?).and_return(true) }
end

RSpec.configure do |config|
  config.include WhatsappQrSpecHelpers
end
