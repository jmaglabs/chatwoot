require 'rails_helper'

RSpec.describe Webmail::Remote::Client, :webmail do
  let(:imap) { fake_mail_server }
  let(:inbox) { create(:channel_email, :microsoft_email).inbox }

  before { imap.add_folder('INBOX') }

  it 'signs in with the provider token and always leaves' do
    expect(described_class.open(inbox, &:folders).size).to eq(1)

    token = inbox.channel.provider_config['access_token']
    expect(imap.commands).to eq([[:authenticate, 'XOAUTH2', 'email@example.com', token], [:list], [:disconnect]])
  end

  it 'signs in with the password on a common IMAP server' do
    described_class.open(create(:channel_email, :imap_email).inbox, &:folders)

    expect(imap.commands.first).to eq([:authenticate, 'plain', 'email@example.com', 'random-password'])
  end

  it 'signs in with the Google token' do
    channel = create(:channel_email, :microsoft_email, provider: 'google')
    token = instance_double(Google::RefreshOauthTokenService, access_token: 'google-token')
    allow(Google::RefreshOauthTokenService).to receive(:new).and_return(token)

    described_class.open(channel.inbox, &:folders)

    expect(imap.commands.first).to eq([:authenticate, 'XOAUTH2', 'email@example.com', 'google-token'])
  end

  it 'explains what went wrong' do
    answers = {
      remote_unavailable: [Net::OpenTimeout.new, SocketError.new, Errno::ECONNREFUSED.new, OpenSSL::SSL::SSLError.new],
      remote_login_expired: [OAuth2::Error.new('invalid_grant')]
    }

    answers.each do |key, errors|
      errors.each { |error| expect(remote_error_key { described_class.open(inbox) { raise error } }).to eq(key) }
    end
    expect(imap.count(:disconnect)).to eq(5)
  end

  it 'does not try to sign in when the account waits for a new authorization' do
    inbox.channel.prompt_reauthorization!

    expect(remote_error_key { described_class.open(inbox, &:folders) }).to eq(:remote_login_expired)
    expect(imap.commands).to be_empty
  end

  it 'asks to sign in again when the token cannot be renewed' do
    inbox.channel.update!(provider_config: {})

    expect(remote_error_key { described_class.open(inbox, &:folders) }).to eq(:remote_login_expired)
  end

  it 'does not read an inbox with IMAP turned off' do
    expect(remote_error_key { described_class.open(create(:channel_email).inbox, &:folders) }).to eq(:remote_disabled)
  end
end
