require 'rails_helper'

RSpec.describe ShortLinks do
  def with_domain(value, frontend: 'https://app.example.com', helpcenter: nil, &)
    with_modified_env(SHORT_LINKS_DOMAIN: value, FRONTEND_URL: frontend, HELPCENTER_URL: helpcenter, &)
  end

  it 'is off without the variable' do
    with_domain(nil) do
      expect(described_class).not_to be_enabled
      expect(described_class).to have_attributes(host: nil, base_url: nil)
      expect(described_class.url_for('promo')).to be_nil
      expect(described_class.host?('go.example.com')).to be(false)
    end
  end

  it 'reads a domain, with https when nothing else is said' do
    with_domain('go.example.com') do
      expect(described_class).to be_enabled
      expect(described_class).to have_attributes(host: 'go.example.com', base_url: 'https://go.example.com')
      expect(described_class.url_for('promo')).to eq('https://go.example.com/promo')
    end
  end

  it 'reads the address as it is usually typed' do
    {
      '  HTTPS://Go.Example.com/ ' => 'https://go.example.com',
      'http://go.example.com' => 'http://go.example.com',
      'https://go.example.com:8443' => 'https://go.example.com:8443',
      'http://localhost:3100' => 'http://localhost:3100',
      'go.example.com.' => 'https://go.example.com',
      'xn--caf-dma.example' => 'https://xn--caf-dma.example'
    }.each do |typed, base_url|
      with_domain(typed) { expect(described_class.base_url).to eq(base_url), typed }
    end
  end

  it 'is off when the value is not the address of a site' do
    ['go.example.com/links', 'https://go.example.com/?a=1', 'ftp://go.example.com', 'https://user:pass@go.example.com',
     'go example.com', '-go.example.com', 'go_links.example.com', 'https://', '*.example.com', ' '].each do |typed|
      with_domain(typed) { expect(described_class).not_to be_enabled, typed }
    end
  end

  it 'is off when the value has more than one domain: it takes one address, not a list' do
    ['go.example.com,l.example.org', 'go.example.com, l.example.org', 'go.example.com l.example.org', 'go.example.com;l.example.org',
     'go.example.com|l.example.org', "go.example.com\nl.example.org", 'https://go.example.com,https://l.example.org',
     'https://go.example.com https://l.example.org'].each do |typed|
      with_domain(typed) do
        expect(described_class).not_to be_enabled, typed
        expect(described_class.url_for('promo')).to be_nil, typed
        expect(described_class.host?('go.example.com')).to be(false), typed
        expect(described_class.host?('l.example.org')).to be(false), typed
      end
    end
  end

  it 'is off when the address is the one of the panel or of the help center, which would stop opening' do
    with_domain('app.example.com') { expect(described_class).not_to be_enabled }
    with_domain('https://APP.example.com:443') { expect(described_class).not_to be_enabled }
    with_domain('help.example.com', helpcenter: 'https://help.example.com') { expect(described_class).not_to be_enabled }
    with_domain('go.example.com', helpcenter: 'https://help.example.com') { expect(described_class).to be_enabled }
  end

  it 'knows the address of the panel also when it was written without http:// or https://' do
    with_domain('app.example.com', frontend: 'app.example.com') { expect(described_class).not_to be_enabled }
    with_domain('app.example.com', frontend: ' APP.example.com:3000 ') { expect(described_class).not_to be_enabled }
    with_domain('help.example.com', helpcenter: 'help.example.com') { expect(described_class).not_to be_enabled }
    with_domain('go.example.com', frontend: 'app.example.com') { expect(described_class).to be_enabled }
    with_domain('go.example.com', frontend: 'not an address', helpcenter: '') { expect(described_class).to be_enabled }
  end

  it 'says why in the log' do
    allow(Rails.logger).to receive(:warn)
    with_domain('app.example.com') { described_class.enabled? }
    expect(Rails.logger).to have_received(:warn).with('SHORT_LINKS_DOMAIN is the address of the panel or of the help center: short links are off.')
  end

  it 'says in the log that the value is not a valid address, a list of domains included, once for each value it reads' do
    allow(Rails.logger).to receive(:warn)
    [nil, 'go.example.com'].each { |typed| with_domain(typed) { described_class.enabled? } }
    expect(Rails.logger).not_to have_received(:warn).with(a_string_starting_with('SHORT_LINKS_DOMAIN'))

    ['go.example.com,l.example.org', 'go.example.com l.example.org', 'go.example.com/links'].each do |typed|
      with_domain(typed) { 3.times { described_class.enabled? } }
    end
    expect(Rails.logger).to have_received(:warn).with('SHORT_LINKS_DOMAIN is not a valid address: short links are off.').exactly(3).times
  end

  it 'knows its own host as it comes in a request' do
    with_domain('go.example.com') do
      ['go.example.com', 'GO.Example.com', 'go.example.com:443', 'go.example.com.', ' go.example.com '].each do |name|
        expect(described_class.host?(name)).to be(true), name
      end
      ['app.example.com', 'go.example.com.evil.example', 'xgo.example.com', '', nil].each do |name|
        expect(described_class.host?(name)).to be(false), name.inspect
      end
    end
  end

  it 'follows the variable when it changes' do
    with_domain('go.example.com') { expect(described_class.host).to eq('go.example.com') }
    with_domain('l.example.org') { expect(described_class.host).to eq('l.example.org') }
    with_domain(nil) { expect(described_class.host).to be_nil }
  end
end
