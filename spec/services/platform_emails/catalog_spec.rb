require 'rails_helper'

RSpec.describe PlatformEmails::Catalog do
  # Conversation emails and inboxes with their own SMTP belong to each account.
  let(:not_recorded) do
    %w[ConversationReplyMailer PortalInstructionsMailer AgentNotifications::ConversationNotificationsMailer
       TeamNotifications::AutomationNotificationMailer AdministratorNotifications::BaseMailer ApplicationMailer]
  end

  it 'decides about every mailer of the app' do
    folder = Rails.root.join('app/mailers')
    mailers = folder.glob('**/*_mailer.rb').map { |file| file.relative_path_from(folder).to_s.delete_suffix('.rb').camelize }

    expect(mailers).to match_array(not_recorded + described_class::MAILERS.keys - ['Devise::Mailer'])
  end

  it 'knows the actions of the mailers with more than one kind' do
    described_class::MAILERS.select { |_name, actions| actions.is_a?(Hash) }.each do |name, actions|
      expect(name.constantize.action_methods).to include(*actions.keys)
    end
    recorded = AdministratorNotifications::AccountNotificationMailer.public_instance_methods(false).map(&:to_s)
    expect(described_class::MAILERS['AdministratorNotifications::AccountNotificationMailer'].keys).to match_array(recorded)
  end

  it 'has a text for every kind, state, source and reason in both languages' do
    reasons = SmtpFailure::REASONS.keys + %w[certificate wrong_security starttls_unsupported login_refused message_refused unexpected
                                             no_recipient try_later recipient_refused password_unreadable build_failed]
    keys = { kinds: described_class::KINDS, states: PlatformEmailDelivery.states.keys, smtp_sources: %w[super_admin stack none], reasons: reasons }

    %w[en pt_BR].product(keys.to_a).each do |locale, (group, names)|
      missing = names.reject { |name| I18n.exists?("super_admin.email_audits.#{group}.#{name}", locale, fallback: false) }
      expect(missing).to be_empty, "#{locale} #{group}: #{missing}"
    end
    expect(described_class::KINDS).to include(*described_class::MAILERS.values.flat_map { |kinds| kinds.is_a?(Hash) ? kinds.values : kinds })
  end

  it 'tells an invitation, a sign up and a new address apart' do
    account = create(:account)
    admin = create(:user, account: account, role: :administrator)
    invited = create(:user, skip_confirmation: false)
    create(:account_user, account: account, user: invited, inviter: admin)
    kind = ->(user) { described_class.kind_for('Devise::Mailer', 'confirmation_instructions', user) }

    expect(kind.call(invited)).to eq('user_invitation')
    expect(kind.call(create(:user, skip_confirmation: false))).to eq('user_confirmation')
    expect(kind.call(create(:user, unconfirmed_email: 'new@example.com'))).to eq('email_change_confirmation')
  end
end
