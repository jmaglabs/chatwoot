require 'rails_helper'

RSpec.describe SharedAttachments::MapLink do
  let(:short) { 'https://maps.app.goo.gl/AbC123' }
  let(:full) { 'https://www.google.com.br/maps/place/Loja/@-23.55,-46.63,17z' }

  it 'returns the Google Maps link, through another short link too, and never opens it' do
    stub_request(:get, 'https://goo.gl/maps/xyz').to_return(status: 302, headers: { location: short })
    stub_request(:get, short).to_return(status: 302, headers: { location: full })

    expect(described_class.new('https://goo.gl/maps/xyz').resolve).to eq(full)
    expect(a_request(:get, full)).not_to have_been_made
  end

  ['http://maps.app.goo.gl/a', 'https://maps.app.goo.gl.evil.com/a', 'https://user@maps.app.goo.gl/a', 'https://maps.app.goo.gl:8443/a',
   'https://localhost/a', 'https://10.0.0.1/a', 'file:///etc/passwd', 'maps', '', nil].each do |url|
    it "does not open #{url.inspect}" do
      expect(described_class.new(url).resolve).to be_nil
    end
  end

  ['https://evil.com/maps', 'http://169.254.169.254/latest', 'https://google.com.evil.com/maps', nil].each do |target|
    it "refuses a redirect to #{target.inspect}" do
      stub_request(:get, short).to_return(status: 302, headers: { location: target }.compact)
      expect(described_class.new(short).resolve).to be_nil
    end
  end

  it 'gives up on a loop of redirects and on a network failure' do
    stub_request(:get, short).to_return(status: 302, headers: { location: short })
    expect(described_class.new(short).resolve).to be_nil

    stub_request(:get, short).to_timeout
    expect(described_class.new(short).resolve).to be_nil
  end
end
