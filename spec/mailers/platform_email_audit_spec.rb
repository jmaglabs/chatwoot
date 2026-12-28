require 'rails_helper'

# Super Admin > Monitor > Email audit: what is recorded when the platform sends an email.
RSpec.describe 'Audit of the platform emails', type: :mailer do
  include_context 'with installation SMTP encryption'

  let(:account) { create(:account) }
  let!(:admin) { create(:user, account: account, role: :administrator, email: 'admin@example.com') }
  let(:inbox) { create(:inbox, account: account) }

  # Specs without a transaction may leave records of the emails they send.
  before { PlatformEmailDelivery.delete_all }

  around { |example| with_modified_env(SMTP_ADDRESS: 'mail.env.test', FRONTEND_URL: 'https://app.example.com') { example.run } }

  def emails
    PlatformEmailDelivery.order(:id)
  end

  def email
    emails.last
  end

  def notify(mailer)
    "AdministratorNotifications::#{mailer}".constantize.with(account: account)
  end

  def deliver_failing(error)
    allow_any_instance_of(Mail::TestMailer).to receive(:deliver!).and_raise(error) # rubocop:disable RSpec/AnyInstance
    EmailDeliveryTestMailer.delivery_test('agent@example.com', 'Ana').deliver_now
  end

  describe 'what is recorded' do
    it 'records the user emails of Devise' do
      invited = create(:user, skip_confirmation: false, email: 'invited@example.com')
      create(:account_user, account: account, user: invited, inviter: admin)
      emails.delete_all

      %i[confirmation_instructions reset_password_instructions].each do |action|
        Devise::Mailer.public_send(action, invited, 'fixture-token').deliver_now
      end
      Devise::Mailer.password_change(invited).deliver_now

      expect(emails.pluck(:kind)).to eq(%w[user_invitation password_reset password_changed])
      expect(emails.first).to have_attributes(recipients: 'invited@example.com', account_id: account.id, state: 'sent', reason: nil,
                                              smtp_source: 'stack', attempts: 1, message_id: be_present, sender: be_present)
    end

    it 'records the notices to the administrators' do
      export = DataExports::CreationService.new(account: account, initiated_by: admin, options: {}).perform
      rule = create(:automation_rule, account: account)
      notify('ChannelNotificationsMailer').facebook_disconnect(inbox).deliver_now
      notify('IntegrationsNotificationMailer').slack_disconnect.deliver_now
      notify('AccountNotificationMailer').contact_import_failed.deliver_now
      notify('AccountNotificationMailer').contact_export_complete('https://example.com/file', 'asker@example.com').deliver_now
      notify('AccountNotificationMailer').data_export_complete(export).deliver_now
      notify('AccountNotificationMailer').automation_rule_disabled(rule).deliver_now
      notify('AccountNotificationMailer').account_deletion_user_initiated(account, 'reason').deliver_now
      notify('MetaCapiMailer').alert('token_invalid', 'fixture').deliver_now
      notify('SocialMailer').publication_failed(create(:social_publication, account: account)).deliver_now

      expect(emails.pluck(:kind)).to eq(%w[channel_disconnected integration_disconnected contact_import data_export data_export
                                           automation_disabled account_deletion_scheduled meta_capi_alert social_publication_failed])
      expect(emails.pluck(:account_id).uniq).to eq([account.id])
      expect(emails.first.recipients).to eq('admin@example.com')
      expect(emails.fourth.recipients).to eq('asker@example.com')
    end

    it 'records the deleted account notice, the delivery test and the SMTP of Super Admin' do
      create(:installation_config, name: 'CHATWOOT_INSTANCE_ADMIN_EMAIL', value: 'owner@example.com')
      GlobalConfig.clear_cache
      notify('AccountComplianceMailer').account_deleted(account).deliver_now
      FakeSmtpServer.run(tls: :starttls) do |server|
        save_installation_smtp(address: '127.0.0.1', port: server.port, verify_certificate: '0')
        EmailDeliveryTestMailer.delivery_test('agent@example.com', 'Ana').deliver_now
        expect(email.message_id).to eq(server.emails.first.message_id)
      end

      expect(emails.pluck(:kind, :recipients, :smtp_source)).to eq([%w[account_deleted owner@example.com stack],
                                                                    %w[delivery_test agent@example.com super_admin]])
      expect(email.sender).to eq('Painel <painel@admin.test>')
    end

    it 'leaves the emails of each account out' do
      conversation = create(:conversation, account: account, inbox: create(:channel_email, account: account).inbox, assignee: admin)
      message = create(:message, account: account, conversation: conversation, message_type: :outgoing, content: 'Oi')
      team = create(:team, account: account)
      create(:team_member, team: team, user: admin)
      portal = create(:portal, account: account, custom_domain: 'help.example.com')
      emails.delete_all
      ActionMailer::Base.deliveries.clear

      ConversationReplyMailer.with(account: account).email_reply(message).deliver_now
      ConversationReplyMailer.with(account: account).conversation_transcript(conversation, 'customer@example.com').deliver_now
      AgentNotifications::ConversationNotificationsMailer.with(account: account).conversation_assignment(conversation, admin, nil).deliver_now
      TeamNotifications::AutomationNotificationMailer.conversation_creation(conversation, team, 'Oi').deliver_now
      PortalInstructionsMailer.send_cname_instructions(portal: portal, recipient_email: 'dns@example.com').deliver_now

      expect(ActionMailer::Base.deliveries.size).to eq(5)
      expect(emails).to be_empty
    end
  end

  describe 'failures' do
    it 'records an SMTP error that the mailer swallows, and still swallows it' do
      expect { deliver_failing(Net::SMTPSyntaxError.new('501 5.1.3 Bad recipient address syntax')) }.not_to raise_error

      expect(email).to have_attributes(state: 'failed', reason: 'recipient_refused', server_code: '501 5.1.3')
    end

    it 'records an error that makes the job retry, and raises it as before' do
      { Net::SMTPAuthenticationError.new('535 5.7.8 nope') => 'login_refused', Net::SMTPServerBusy.new('421 slow down') => 'try_later',
        Net::SMTPFatalError.new('554 rejected') => 'message_refused', Net::SMTPFatalError.new('550 5.1.1 no such user') => 'recipient_refused',
        Errno::ECONNREFUSED.new => 'connection_refused', Net::ReadTimeout.new => 'timeout' }.each do |error, reason|
        expect { deliver_failing(error) }.to raise_error(error.class)
        expect(email).to have_attributes(state: 'failed', reason: reason)
      end
    end

    it 'records an email that could not be built' do
      save_installation_smtp
      config = InstallationConfig.find_by(name: 'SMTP_SETTINGS')
      config.update!(value: config.value.merge('encrypted_password' => 'not-a-valid-message'))

      expect { EmailDeliveryTestMailer.delivery_test('agent@example.com', 'Ana').deliver_now }
        .to raise_error(InstallationSmtpSettings::UnreadablePasswordError)
      expect(email).to have_attributes(state: 'failed', reason: 'password_unreadable', recipients: 'agent@example.com', smtp_source: 'super_admin')
    end

    it 'tells that there was no email server' do
      with_modified_env(SMTP_ADDRESS: nil) do
        notify('IntegrationsNotificationMailer').slack_disconnect.deliver_now
        EmailDeliveryTestMailer.delivery_test('agent@example.com', 'Ana').deliver_now
        allow_any_instance_of(Mail::TestMailer).to receive(:deliver!).and_raise(Errno::ENOENT) # rubocop:disable RSpec/AnyInstance
        expect { Devise::Mailer.reset_password_instructions(admin, 'token').deliver_now }.to raise_error(Errno::ENOENT)
      end

      expect(emails.pluck(:kind, :state, :recipients, :smtp_source, :reason)).to eq(
        [['integration_disconnected', 'skipped', 'admin@example.com', 'none', nil], ['delivery_test', 'skipped', 'agent@example.com', 'none', nil],
         ['password_reset', 'skipped', 'admin@example.com', 'none', nil]]
      )
      expect(ActionMailer::Base.deliveries).to be_empty
    end

    it 'keeps the retries of the same job in one record' do
      job = ActionMailer::MailDeliveryJob.new('EmailDeliveryTestMailer', 'delivery_test', 'deliver_now', args: ['agent@example.com', 'Ana'])
      outcomes = [-> { raise Net::SMTPServerBusy, '451 try later' }, -> { raise Net::ReadTimeout }, -> {}]
      allow_any_instance_of(Mail::TestMailer).to receive(:deliver!) { outcomes.shift.call } # rubocop:disable RSpec/AnyInstance

      2.times { expect { ActiveJob::Base.execute(job.serialize) }.to raise_error(StandardError) }
      expect(emails.sole).to have_attributes(state: 'failed', reason: 'timeout', attempts: 2)

      ActiveJob::Base.execute(job.serialize)
      expect(emails.sole).to have_attributes(state: 'sent', reason: nil, server_code: nil, attempts: 3)
    end

    it 'never stops an email when the audit cannot be written' do
      allow(PlatformEmailDelivery).to receive(:upsert).and_raise(ActiveRecord::StatementInvalid, 'PG::Error agent@example.com')
      allow(Rails.logger).to receive(:warn)

      expect { EmailDeliveryTestMailer.delivery_test('agent@example.com', 'Ana').deliver_now }
        .to change(ActionMailer::Base.deliveries, :size).by(1)
      expect(emails).to be_empty
      expect(Rails.logger).to have_received(:warn).with('Platform email audit could not write (ActiveRecord::StatementInvalid)')
    end

    it 'never stops an email when the audit cannot read it' do
      allow(PlatformEmails::Catalog).to receive(:kind_for).and_raise(NoMethodError)

      expect { EmailDeliveryTestMailer.delivery_test('agent@example.com', 'Ana').deliver_now }
        .to change(ActionMailer::Base.deliveries, :size).by(1)
    end
  end

  describe 'what is never saved' do
    it 'leaves out the body, the subject, the links, the tokens and the credentials' do
      secrets = ['fixture-token', 'auth/password/edit', 'https://', 'Ana', 'env-user', 'env-secret']
      Devise::Mailer.reset_password_instructions(admin, 'fixture-token').deliver_now
      expect { deliver_failing(Net::SMTPAuthenticationError.new('535 5.7.8 env-user env-secret https://app.example.com?t=fixture-token')) }
        .to raise_error(Net::SMTPAuthenticationError)

      expect(emails.size).to eq(2)
      saved = emails.map { |row| row.attributes.to_json }.join
      secrets.each { |secret| expect(saved).not_to include(secret) }
      expect(saved).not_to include(ActionMailer::Base.deliveries.last.subject)
      expect(email.server_code).to eq('535 5.7.8')
    end

    it 'hides the recipient when the record is printed' do
      EmailDeliveryTestMailer.delivery_test('agent@example.com', 'Ana').deliver_now

      expect(email.inspect).not_to include('agent@example.com')
    end
  end
end
