require 'rails_helper'

RSpec.describe Integrations::ExternalContactLookup::EndpointPolicy do
  describe '.violation' do
    it 'accepts a public https URL' do
      expect(described_class.violation('https://crm.example.com/api/chatwoot/lookup')).to be_nil
      expect(described_class.violation('https://crm.example.com:8443/lookup?source=chatwoot')).to be_nil
    end

    it 'rejects blank, malformed and very long URLs' do
      expect(described_class.violation('')).to eq(:invalid)
      expect(described_class.violation('not a url')).to eq(:invalid)
      expect(described_class.violation('ftp://example.com/file')).to eq(:invalid)
      expect(described_class.violation("https://example.com/#{'a' * 2100}")).to eq(:invalid)
    end

    it 'requires https outside development' do
      expect(described_class.violation('http://crm.example.com/lookup')).to eq(:https_required)
    end

    it 'allows http and any port only in development' do
      allow(Rails.env).to receive(:development?).and_return(true)

      expect(described_class.violation('http://crm.example.com:3000/lookup')).to be_nil
    end

    it 'rejects credentials in the URL' do
      expect(described_class.violation('https://user:secret@crm.example.com/lookup')).to eq(:credentials_in_url)
    end

    it 'rejects internal names and cloud metadata hosts' do
      %w[
        https://localhost/lookup
        https://LOCALHOST./lookup
        https://metadata.google.internal/computeMetadata/v1/
        https://metadata/latest
        https://instance-data/latest
        https://api.localhost/lookup
        https://crm.local/lookup
        https://crm.internal/lookup
        https://printer.home.arpa/lookup
      ].each do |url|
        expect(described_class.violation(url)).to eq(:internal_address), url
      end
    end

    it 'rejects loopback, private, link-local, CGNAT and local IPv6 literals' do
      %w[
        https://127.0.0.1/lookup
        https://10.0.0.5/lookup
        https://172.16.4.1/lookup
        https://192.168.0.10/lookup
        https://169.254.169.254/latest/meta-data/
        https://100.64.0.1/lookup
        https://0.0.0.0/lookup
        https://[::1]/lookup
        https://[fd00::1]/lookup
        https://[fe80::1]/lookup
        https://[::ffff:127.0.0.1]/lookup
      ].each do |url|
        expect(described_class.violation(url)).to eq(:internal_address), url
      end
    end

    it 'accepts a public IP literal' do
      expect(described_class.violation('https://93.184.216.34/lookup')).to be_nil
    end

    it 'only allows the configured ports' do
      expect(described_class.violation('https://crm.example.com:22/lookup')).to eq(:port_not_allowed)

      with_modified_env EXTERNAL_CONTACT_LOOKUP_ALLOWED_PORTS: '443, 9443' do
        expect(described_class.violation('https://crm.example.com:9443/lookup')).to be_nil
        expect(described_class.violation('https://crm.example.com:8443/lookup')).to eq(:port_not_allowed)
      end
    end
  end

  describe '.allowed_schemes' do
    it 'is https only outside development' do
      expect(described_class.allowed_schemes).to eq(%w[https])
    end
  end
end
