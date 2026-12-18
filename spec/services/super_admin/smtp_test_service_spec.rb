require 'rails_helper'

RSpec.describe SuperAdmin::SmtpTestService do
  include_context 'with installation SMTP encryption'

  def perform(server, overrides = {})
    settings = InstallationSmtpSettings.from_form(
      smtp_form({ address: '127.0.0.1', port: server.port, security: 'none', verify_certificate: '0' }.merge(overrides))
    )
    described_class.for_settings(settings, 'dest@example.com').perform
  end

  { none: 'none', starttls: 'starttls', implicit: 'ssl' }.each do |tls, security|
    it "delivers with security #{security}" do
      FakeSmtpServer.run(tls: tls) do |server|
        expect(perform(server, security: security)).to be_success
        expect(server.credentials).to eq(%w[admin-user admin-secret-1])
        expect(server.emails.first).to have_attributes(to: ['dest@example.com'], from: ['painel@admin.test'])
      end
    end
  end

  it 'does not log in when the server has no login' do
    FakeSmtpServer.run do |server|
      expect(perform(server, authentication: 'none')).to be_success
      expect(server.commands.join).not_to include('AUTH')
    end
  end

  it 'explains a refused login without repeating the credentials' do
    encoded = Base64.strict_encode64('admin-secret-1')
    FakeSmtpServer.run(replies: { 'AUTH' => "535 5.7.8 <b>bad</b> admin-user admin-secret-1 #{encoded}" }) do |server|
      result = perform(server)

      expect(result.error).to eq(:login_refused)
      expect(result.detail).to include('535 5.7.8 <b>bad</b> *** *** ***')
      expect(result.detail).not_to include('admin')
    end
  end

  # The length of the user name changes how the password looks inside the combined Base64.
  (6..14).each do |length|
    it "hides the repeated AUTH PLAIN line with a user name of #{length} characters" do
      user_name = 'u' * length
      combined = Base64.strict_encode64("\0#{user_name}\0admin-secret-1")
      FakeSmtpServer.run(replies: { 'AUTH' => "535 bad command: AUTH PLAIN #{combined}" }) do |server|
        result = perform(server, username: user_name)

        expect(server.commands).to include("AUTH PLAIN #{combined}")
        expect(result.detail).to eq('535 bad command: AUTH PLAIN ***')
      end
    end
  end

  it 'explains a refused sender or recipient' do
    FakeSmtpServer.run(replies: { 'MAIL' => '553 sender not allowed' }) do |server|
      expect(perform(server)).to have_attributes(error: :message_refused, detail: '553 sender not allowed')
    end
    FakeSmtpServer.run(replies: { 'RCPT' => '550 no such user' }) do |server|
      expect(perform(server)).to have_attributes(error: :message_refused, detail: '550 no such user')
    end
  end

  it 'explains a security that does not match the port' do
    FakeSmtpServer.run { |server| expect(perform(server, security: 'ssl').error).to eq(:wrong_security) }
    FakeSmtpServer.run { |server| expect(perform(server, security: 'starttls').error).to eq(:starttls_unsupported) }
    FakeSmtpServer.run(replies: { 'AUTH' => '530 5.7.0 Must issue a STARTTLS command first' }) do |server|
      expect(perform(server).error).to eq(:wrong_security)
    end
  end

  it 'refuses a certificate that is not valid unless the check is off' do
    FakeSmtpServer.run(tls: :starttls) do |server|
      expect(perform(server, security: 'starttls', verify_certificate: '1').error).to eq(:certificate)
      expect(server.credentials).to be_nil
    end
  end

  it 'explains a closed port, an unknown server and a silent server' do
    stub_const("#{described_class}::STEP_TIMEOUT", 1)
    closed = FakeSmtpServer.new.tap(&:stop)
    expect(perform(closed).error).to eq(:connection_refused)

    FakeSmtpServer.run(silent: true) { |server| expect(perform(server).error).to eq(:timeout) }

    allow(TCPSocket).to receive(:open).and_raise(SocketError, 'getaddrinfo: Name or service not known')
    expect(perform(closed, address: 'missing.test').error).to eq(:server_not_found)
  end

  it 'stops at the total time limit' do
    stub_const("#{described_class}::TOTAL_TIMEOUT", 1)
    FakeSmtpServer.run(silent: true) { |server| expect(perform(server).error).to eq(:timeout) }
  end

  it 'blocks internal addresses on Chatwoot Cloud' do
    allow(ChatwootApp).to receive(:chatwoot_cloud?).and_return(true)
    FakeSmtpServer.run do |server|
      expect(perform(server).error).to eq(:address_not_allowed)
      expect(server.commands).to be_empty
    end
  end

  it 'never logs the password' do
    allow(Rails.logger).to receive(:warn)
    FakeSmtpServer.run(replies: { 'AUTH' => '535 admin-secret-1' }) { |server| perform(server) }

    expect(Rails.logger).to have_received(:warn).with('SMTP test failed: login_refused (Net::SMTPAuthenticationError)')
  end

  it 'tests the settings of the stack with its own sender' do
    FakeSmtpServer.run do |server|
      allow(ActionMailer::Base).to receive(:smtp_settings)
        .and_return(address: '127.0.0.1', port: server.port, user_name: 'env-user', password: 'env-secret', authentication: :plain)
      with_modified_env(MAILER_SENDER_EMAIL: 'Stack <stack@env.test>') do
        expect(described_class.for_stack('dest@example.com').perform).to be_success
      end

      expect(server.credentials).to eq(%w[env-user env-secret])
      expect(server.emails.first.from).to eq(['stack@env.test'])
    end
  end
end
