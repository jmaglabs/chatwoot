require 'rails_helper'

# The fetch talks to a server on a local port, so each example sees what the provider would see.
RSpec.describe Imap::BaseFetchEmailService do
  let(:server) { FakeImapServer.new }
  let(:channel) { create(:channel_email, **server.channel_attributes) }
  let(:service) { Imap::FetchEmailService.new(channel: channel) }

  after { server.stop }

  it 'reads the new emails and ends the session' do
    message_id = server.add_email(date: Time.current)

    expect(service.perform.map(&:message_id)).to eq([message_id])
    expect(server.commands).to eq(%w[AUTHENTICATE SELECT SEARCH FETCH FETCH LOGOUT])
    expect(server.open_sessions).to eq(0)
  end

  it 'closes the socket after the LOGOUT' do
    imap = SafeMailServer::ImapClient.new('127.0.0.1', port: server.port, ssl: false)
    allow(SafeMailServer::ImapClient).to receive(:new).and_return(imap)

    service.perform

    expect(imap).to be_disconnected
  end

  it 'leaves no session open when the server refuses the sign in' do
    server.replies['AUTHENTICATE'] = 'NO AUTHENTICATE failed.'

    expect { service.perform }.to raise_error(Net::IMAP::NoResponseError, 'AUTHENTICATE failed.')
    expect(server.sessions).to eq(1)
    expect(server.open_sessions).to eq(0)
  end

  it 'leaves no session open when the server accepts the sign in and refuses the mailbox' do
    server.replies['SELECT'] = 'BAD Not connected.'

    expect { service.perform }.to raise_error(Net::IMAP::BadResponseError, 'Not connected.')
    expect(server.count('LOGOUT')).to eq(1)
    expect(server.open_sessions).to eq(0)
  end

  it 'leaves no session open when the fetch fails halfway' do
    server.add_email(date: Time.current)
    server.replies['FETCH'] = 'NO Server busy.'

    expect { service.perform }.to raise_error(Net::IMAP::NoResponseError, 'Server busy.')
    expect(server.count('LOGOUT')).to eq(1)
    expect(server.open_sessions).to eq(0)
  end

  it 'gives up on a server that stops answering and closes the session' do
    stub_const('Imap::BaseFetchEmailService::COMMAND_TIMEOUT', 0.2)
    stub_const('Imap::Connection::LOGOUT_TIMEOUT', 0.2)
    server.replies.merge!('SEARCH' => :silence, 'LOGOUT' => :silence)

    expect { service.perform }.to raise_error(Timeout::Error)
    expect(server.commands).to eq(%w[AUTHENTICATE SELECT SEARCH LOGOUT])
    expect(server.open_sessions).to eq(0)
  end

  it 'gives up on a server that does not answer the sign in' do
    stub_const('Imap::BaseFetchEmailService::COMMAND_TIMEOUT', 0.2)
    stub_const('Imap::Connection::LOGOUT_TIMEOUT', 0.2)
    server.replies.merge!('AUTHENTICATE' => :silence, 'LOGOUT' => :silence)

    expect { service.perform }.to raise_error(Timeout::Error)
    expect(server.open_sessions).to eq(0)
  end

  context 'when the account signs in with a provider token' do
    let(:channel) do
      create(:channel_email, :microsoft_email, **server.channel_attributes.except(:imap_password, :imap_authentication))
    end
    let(:service) { Imap::MicrosoftFetchEmailService.new(channel: channel) }

    it 'opens no session only to close it when there is no token' do
      channel.update!(provider_config: {})

      expect(service.perform).to be_nil
      expect(server.sessions).to eq(0)
    end

    it 'opens no session when the token is not renewed' do
      channel.update!(provider_config: channel.provider_config.merge('expires_on' => 1.hour.ago.to_s))
      stub_request(:post, %r{/oauth2/v2.0/token}).to_return(status: 400, body: { error: 'invalid_grant' }.to_json,
                                                            headers: { 'Content-Type' => 'application/json' })

      expect { service.perform }.to raise_error(OAuth2::Error)
      expect(server.sessions).to eq(0)
    end

    it 'signs in with the token' do
      service.perform

      expect(server.commands).to eq(%w[AUTHENTICATE SELECT SEARCH LOGOUT])
      expect(server.open_sessions).to eq(0)
    end
  end

  it 'frees its place among the sessions of the inbox however it ends' do
    limit = Imap::ConnectionLimit.new(channel.inbox)
    server.replies['SELECT'] = 'BAD Not connected.'

    4.times { expect { service.perform }.to raise_error(Net::IMAP::BadResponseError) }

    expect(Array.new(4) { limit.take_for_webmail(20) }).to all(be_present)
  ensure
    Redis::Alfred.delete(format(Imap::ConnectionLimit::KEY, inbox_id: channel.inbox.id))
  end
end
