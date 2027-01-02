require 'rails_helper'

RSpec.describe Webmail::Remote::Client, :webmail do
  let(:imap) { fake_mail_server }
  let(:inbox) { create(:channel_email, :microsoft_email).inbox }

  before { imap.add_folder('INBOX') }

  after { Redis::Alfred.delete(format(Imap::ConnectionLimit::KEY, inbox_id: inbox.id)) }

  def refusal(text)
    Net::IMAP::NoResponseError.new(Net::IMAP::TaggedResponse.new('A1', 'NO', Net::IMAP::ResponseText.new(nil, text), ''))
  end

  it 'signs in with the provider token and always ends the session' do
    expect(described_class.open(inbox, &:folders).size).to eq(1)

    token = inbox.channel.provider_config['access_token']
    expect(imap.commands).to eq([[:authenticate, 'XOAUTH2', 'email@example.com', token], [:list], [:logout], [:disconnect]])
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
    expect(imap.count(:logout)).to eq(5)
    expect(imap.count(:disconnect)).to eq(5)
  end

  it 'tells a sign in the mail server refused from a login that expired, and closes the session' do
    allow(imap).to receive(:authenticate).and_raise(refusal('AUTHENTICATE failed.'))

    expect(remote_error_key { described_class.open(inbox, &:folders) }).to eq(:remote_login_refused)
    expect(imap.count(:disconnect)).to eq(1)
  end

  it 'reads an inbox only a few times at once' do
    stub_const('Webmail::Remote::Client::SLOT_WAIT', 0)
    limit = Imap::ConnectionLimit.new(inbox)
    sessions = Array.new(4) { limit.take_for_webmail(20) }

    expect(remote_error_key { described_class.open(inbox, &:folders) }).to eq(:remote_busy)
    expect(imap.commands).to be_empty

    limit.release(sessions.first)
    expect(described_class.open(inbox, &:folders).size).to eq(1)
  end

  it 'waits a moment for a session of the inbox to be free' do
    stub_const('Webmail::Remote::Client::SLOT_RETRY', 0.01)
    limit = Imap::ConnectionLimit.new(inbox)
    sessions = Array.new(4) { limit.take_for_webmail(20) }
    allow(limit).to receive(:take_for_webmail).and_wrap_original do |take, seconds|
      limit.release(sessions.pop)
      take.call(seconds)
    end
    allow(Imap::ConnectionLimit).to receive(:new).and_return(limit)

    expect(described_class.open(inbox, &:folders).size).to eq(1)
  end

  it 'frees its session of the inbox however it ends' do
    4.times { remote_error_key { described_class.open(inbox) { raise SocketError } } }
    4.times { described_class.open(inbox, &:folders) }

    expect(Array.new(4) { Imap::ConnectionLimit.new(inbox).take_for_webmail(20) }).to all(be_present)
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
