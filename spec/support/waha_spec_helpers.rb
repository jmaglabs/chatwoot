module WahaSpecHelpers
  WAHA_TEST_URL = 'https://waha.test'.freeze
  WAHA_TEST_KEY = 'fake-waha-key'.freeze
  WAHA_SESSION_URL = %r{\Ahttps://waha\.test/api/sessions/cw_[^/]+\z}

  def stub_waha_config(enabled: true, api_url: WAHA_TEST_URL, api_key: WAHA_TEST_KEY)
    allow(Whatsapp::Waha::Config).to receive_messages(enabled?: enabled, api_url: api_url, api_key: api_key)
  end

  # Session creation that runs after a WAHA channel is committed.
  def stub_waha_session_setup
    stub_request(:get, WAHA_SESSION_URL).to_return(status: 404, body: '{}', headers: waha_json_headers)
    stub_request(:post, "#{WAHA_TEST_URL}/api/sessions")
      .to_return(status: 201, body: { name: 'cw_session', status: 'STARTING' }.to_json, headers: waha_json_headers)
  end

  def create_waha_channel(account: nil, phone_number: '+5511988887777')
    stub_waha_config
    stub_waha_session_setup
    attributes = { provider: 'waha', provider_config: {}, phone_number: phone_number, sync_templates: false }
    attributes[:account] = account if account
    create(:channel_whatsapp, **attributes).reload
  end

  def waha_json_headers
    { 'Content-Type' => 'application/json' }
  end

  def waha_url(path)
    "#{WAHA_TEST_URL}#{path}"
  end
end

RSpec.configure do |config|
  config.include WahaSpecHelpers
end
