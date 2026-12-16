require 'rails_helper'

RSpec.describe Whatsapp::Waha::Client do
  let(:client) { described_class.new(base_url: 'https://waha.test/', api_key: 'fake-waha-key') }

  it 'refuses to run without a URL or key' do
    expect { described_class.new(base_url: '', api_key: 'k') }.to raise_error(Whatsapp::Waha::Client::NotConfiguredError)
    expect { described_class.new(base_url: 'https://waha.test', api_key: ' ') }.to raise_error(Whatsapp::Waha::Client::NotConfiguredError)
  end

  it 'sends the API key and parses the server version' do
    stub_request(:get, 'https://waha.test/api/server/version')
      .with(headers: { 'X-Api-Key' => 'fake-waha-key' })
      .to_return(status: 200, body: { version: '2026.11.1', engine: 'NOWEB', tier: 'CORE' }.to_json, headers: waha_json_headers)

    expect(client.server_version).to include('version' => '2026.11.1', 'engine' => 'NOWEB')
  end

  it 'raises an error with the HTTP status and the WAHA message' do
    stub_request(:get, 'https://waha.test/api/sessions/cw_1_abc')
      .to_return(status: 404, body: { message: 'Session not found' }.to_json, headers: waha_json_headers)

    expect { client.session('cw_1_abc') }.to raise_error(Whatsapp::Waha::Client::Error) { |error|
      expect(error).to be_not_found
      expect(error.message).to eq('WAHA returned HTTP 404: Session not found')
    }
  end

  it 'reports network failures without the URL or key' do
    stub_request(:get, 'https://waha.test/api/server/version').to_raise(SocketError.new('getaddrinfo failed for waha.test'))

    expect { client.server_version }.to raise_error(Whatsapp::Waha::Client::Error, 'WAHA request failed: SocketError')
  end

  it 'posts messages to the send endpoint of the kind' do
    request = stub_request(:post, 'https://waha.test/api/sendVoice')
              .with(body: { session: 's', chatId: '1@c.us' }.to_json)
              .to_return(status: 201, body: { id: 'true_1@c.us_X' }.to_json, headers: waha_json_headers)

    client.send_message(:voice, { session: 's', chatId: '1@c.us' })

    expect(request).to have_been_requested
  end

  describe '#file_url' do
    it 'keeps only the files API path on the configured server' do
      expect(client.file_url('http://waha-internal:3000/api/files/cw_1/ABC.jpeg')).to eq('https://waha.test/api/files/cw_1/ABC.jpeg')
    end

    it 'rejects other paths and traversal' do
      expect(client.file_url('https://evil.test/steal')).to be_nil
      expect(client.file_url('https://waha.test/api/files/../sessions')).to be_nil
      expect(client.file_url('not a url %%')).to be_nil
    end
  end

  it 'downloads media from the configured server with the API key' do
    download = stub_request(:get, 'https://waha.test/api/files/cw_1/ABC.jpeg')
               .with(headers: { 'X-Api-Key' => 'fake-waha-key' })
               .to_return(status: 200, body: 'jpeg-bytes', headers: { 'Content-Type' => 'image/jpeg' })

    file = client.download('http://other-host/api/files/cw_1/ABC.jpeg', max_size: 1.megabyte)

    expect(download).to have_been_requested
    expect(file.read).to eq('jpeg-bytes')
  end

  it 'does not follow redirects, so the key never leaves the WAHA server' do
    stub_request(:get, 'https://waha.test/api/server/version').to_return(status: 302, headers: { 'Location' => 'https://evil.test/' })
    stub_request(:get, 'https://waha.test/api/files/cw_1/ABC.jpeg').to_return(status: 302, headers: { 'Location' => 'https://evil.test/x' })
    evil = stub_request(:get, %r{\Ahttps://evil\.test/})

    expect { client.server_version }.to raise_error(Whatsapp::Waha::Client::Error, /HTTP 302/)
    expect { client.download('https://waha.test/api/files/cw_1/ABC.jpeg', max_size: 1.megabyte) }.to raise_error(Down::Error)
    expect(evil).not_to have_been_requested
  end

  it 'does not download from outside the files API' do
    expect { client.download('https://evil.test/x.jpeg', max_size: 1.megabyte) }
      .to raise_error(Whatsapp::Waha::Client::Error, 'Media URL outside the WAHA files API')
  end
end
