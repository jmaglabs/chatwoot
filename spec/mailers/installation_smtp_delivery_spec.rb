require 'rails_helper'

# Every system email must leave through the SMTP server saved in Super Admin, and only with its settings.
RSpec.describe 'System emails with the SMTP of Super Admin', type: :mailer do
  include_context 'with installation SMTP encryption'

  # All the SMTP_* settings the stack may have, to prove none of them reaches the other server.
  let(:stack_settings) do
    { address: 'mail.env.test', port: 2525, domain: 'env.test', user_name: 'env-user', password: 'env-secret', authentication: :login,
      enable_starttls_auto: true, openssl_verify_mode: 'none', ssl: true, tls: true, open_timeout: 99, read_timeout: 99 }
  end
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, email: 'agent@example.com') }

  around do |example|
    with_modified_env(SMTP_ADDRESS: 'mail.env.test', MAILER_SENDER_EMAIL: 'Stack <stack@env.test>', FRONTEND_URL: 'https://app.example.com') do
      original = ActionMailer::Base.smtp_settings
      ActionMailer::Base.smtp_settings = stack_settings
      example.run
    ensure
      ActionMailer::Base.smtp_settings = original
    end
  end

  def settings_of(mail)
    mail.message.delivery_method.settings
  end

  it 'uses only the saved settings, never a value of the stack' do
    save_installation_smtp
    mail = EmailDeliveryTestMailer.delivery_test('agent@example.com', 'Ana')

    expect(mail.message.delivery_method).to be_a(InstallationSmtpSettings::Delivery)
    expect(mail.from).to eq(['painel@admin.test'])
    expect(settings_of(mail)).to eq(
      address: 'mail.admin.test', port: 587, domain: 'admin.test', user_name: 'admin-user', password: 'admin-secret-1', authentication: :plain,
      tls: false, ssl: nil, enable_starttls: true, enable_starttls_auto: false, openssl_verify_mode: 'peer', open_timeout: 15, read_timeout: 30
    )
  end

  it 'follows a change or a removal in the next email, without a restart' do
    send_mail = -> { EmailDeliveryTestMailer.delivery_test('agent@example.com', 'Ana') }
    expect(send_mail.call.message.delivery_method).to be_a(Mail::TestMailer)
    expect(send_mail.call.from).to eq(['stack@env.test'])

    save_installation_smtp
    save_installation_smtp(address: 'mail2.admin.test')
    expect(settings_of(send_mail.call)).to include(address: 'mail2.admin.test')

    InstallationSmtpSettings.clear!
    expect(send_mail.call.message.delivery_method).to be_a(Mail::TestMailer)
    expect(send_mail.call.from).to eq(['stack@env.test'])
  end

  it 'covers invites, password resets, notifications and reports' do
    save_installation_smtp
    conversation = create(:conversation, account: account, assignee: agent)
    mails = [
      Devise::Mailer.confirmation_instructions(agent, 'token'),
      Devise::Mailer.reset_password_instructions(agent, 'token'),
      AgentNotifications::ConversationNotificationsMailer.with(account: account).conversation_assignment(conversation, agent, nil),
      AdministratorNotifications::AccountNotificationMailer.with(account: account).contact_export_complete('https://example.com/f', agent.email)
    ]

    mails.each do |mail|
      expect(settings_of(mail)).to include(address: 'mail.admin.test', password: 'admin-secret-1')
      expect(mail.from).to eq(['painel@admin.test'])
    end
  end

  it 'sends without any SMTP in the stack' do
    save_installation_smtp
    with_modified_env(SMTP_ADDRESS: nil) do
      expect(settings_of(EmailDeliveryTestMailer.delivery_test('agent@example.com', 'Ana'))).to include(address: 'mail.admin.test')
    end
  end

  it 'stops instead of using the stack when the saved password cannot be read' do
    save_installation_smtp
    config = InstallationConfig.find_by(name: 'SMTP_SETTINGS')
    config.update!(value: config.value.merge('encrypted_password' => 'not-a-valid-message'))

    expect { EmailDeliveryTestMailer.delivery_test('agent@example.com', 'Ana').deliver_now }
      .to raise_error(InstallationSmtpSettings::UnreadablePasswordError)
  end

  it 'delivers to the server for real, logged in with the saved user' do
    FakeSmtpServer.run(tls: :starttls) do |server|
      save_installation_smtp(address: '127.0.0.1', port: server.port, verify_certificate: '0')
      EmailDeliveryTestMailer.delivery_test('agent@example.com', 'Ana').deliver_now

      expect(server.commands).to include('EHLO admin.test', 'STARTTLS')
      expect(server.credentials).to eq(%w[admin-user admin-secret-1])
      expect(server.emails.first).to have_attributes(to: ['agent@example.com'], from: ['painel@admin.test'])
    end
  end

  describe 'conversation replies' do
    let(:conversation) { create(:conversation, account: account, inbox: channel.inbox, assignee: agent) }
    let(:message) { create(:message, account: account, conversation: conversation, message_type: :outgoing, content: 'Oi') }
    let(:mail) { ConversationReplyMailer.email_reply(message) }

    before { save_installation_smtp }

    context 'when the inbox has no SMTP of its own' do
      let(:channel) { create(:channel_email, account: account) }

      it 'uses the saved server' do
        expect(settings_of(mail)).to include(address: 'mail.admin.test', user_name: 'admin-user')
      end
    end

    context 'when the inbox has its own SMTP' do
      let(:channel) do
        create(:channel_email, account: account, smtp_enabled: true, smtp_address: 'mail.inbox.test', smtp_port: 587,
                               smtp_login: 'inbox-user', smtp_password: 'inbox-secret')
      end

      it 'keeps it' do
        expect(settings_of(mail)).to include(address: 'mail.inbox.test', user_name: 'inbox-user', password: 'inbox-secret')
        expect(mail.message.delivery_method).not_to be_a(InstallationSmtpSettings::Delivery)
      end
    end
  end

  it 'uses the sender of Super Admin where the app compares or shows the system sender' do
    save_installation_smtp
    account.update!(support_email: nil)

    expect(account.support_email).to eq('Painel <painel@admin.test>')
    expect(MailPresenter.new(Mail.new(from: 'painel@admin.test'))).to be_notification_email_from_chatwoot
  end
end
