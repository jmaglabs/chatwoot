require 'rails_helper'

RSpec.describe Whatsapp::Qr::Settings do
  include_context 'with whatsapp qr providers'

  def stored_value(provider)
    InstallationConfig.find_by(name: "WHATSAPP_QR_#{provider.upcase}")&.value
  end

  it 'saves the key encrypted, in a locked installation config, with only its last 4 characters in clear' do
    configure_qr_provider('evolution', api_key: 'fake-evolution-key-1234')

    config = InstallationConfig.find_by(name: 'WHATSAPP_QR_EVOLUTION')
    expect(config.locked).to be(true)
    expect(config.value.to_json).not_to include('fake-evolution-key-1234')
    expect(config.value).to include('enabled' => true, 'api_url' => 'https://evolution.test', 'api_key_hint' => '1234')
    expect(described_class.for('evolution').api_key).to eq('fake-evolution-key-1234')
  end

  it 'is available only when on, with a URL and a key' do
    expect(described_class.for('uazapi')).not_to be_available

    configure_qr_provider('uazapi')
    expect(described_class.for('uazapi')).to be_available
    expect(Whatsapp::Qr::Providers.available_keys).to eq(['uazapi'])

    configure_qr_provider('uazapi', enabled: false, api_key: '')
    expect(described_class.for('uazapi')).not_to be_available
  end

  it 'uses the public Z-API address when no URL is typed' do
    settings = described_class.from_form('zapi', enabled: '1', api_url: '', api_key: 'fake-zapi-client-token')

    expect(settings.api_url).to eq('https://api.z-api.io')
  end

  it 'keeps the saved key when the field is left blank on the same server' do
    configure_qr_provider('evolution', api_key: 'fake-evolution-key-1234')

    settings = described_class.from_form('evolution', enabled: '1', api_url: 'https://evolution.test/', api_key: '')

    expect(settings.save).to be(true)
    expect(described_class.for('evolution').api_key).to eq('fake-evolution-key-1234')
  end

  it 'asks for the key again when the URL points to another server' do
    configure_qr_provider('evolution', api_key: 'fake-evolution-key-1234')

    settings = described_class.from_form('evolution', enabled: '1', api_url: 'https://other-server.test', api_key: '')

    expect(settings.save).to be(false)
    expect(settings.errors[:api_key]).to include(I18n.t('super_admin.whatsapp_qr.errors.key_required'))
    expect(described_class.for('evolution').api_url).to eq('https://evolution.test')
  end

  it 'rejects URLs that are not http(s) or carry credentials' do
    %w[ftp://evolution.test https://user:pass@evolution.test not-a-url].each do |url|
      settings = described_class.from_form('evolution', enabled: '1', api_url: url, api_key: 'fake-key')

      expect(settings).not_to be_valid
      expect(settings.errors[:api_url]).to include(I18n.t('super_admin.whatsapp_qr.errors.url_invalid'))
    end
  end

  it 'rejects keys with spaces' do
    settings = described_class.from_form('uazapi', enabled: '1', api_url: 'https://uazapi.test', api_key: 'fake key')

    expect(settings).not_to be_valid
    expect(settings.errors[:api_key]).to include(I18n.t('super_admin.whatsapp_qr.errors.key_invalid'))
  end

  it 'refuses to save a key without Active Record encryption' do
    allow(Whatsapp::Qr::Secret).to receive(:available?).and_return(false)
    settings = described_class.from_form('uazapi', enabled: '1', api_url: 'https://uazapi.test', api_key: 'fake-key')

    expect(settings.save).to be(false)
    expect(settings.errors[:api_key]).to include(I18n.t('super_admin.whatsapp_qr.errors.encryption_unavailable'))
    expect(stored_value('uazapi')).to be_nil
  end

  describe Whatsapp::Qr::Secret do
    it 'hides short keys entirely' do
      expect(described_class.hint('12345678')).to be_nil
      expect(described_class.hint('123456789')).to eq('6789')
    end

    it 'raises a provider error for a key it cannot read' do
      expect { described_class.decrypt('not-a-ciphertext') }.to raise_error(Whatsapp::Qr::Client::Error)
    end
  end
end
