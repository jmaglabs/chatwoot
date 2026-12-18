# Saves SMTP settings in Super Admin. The password is encrypted (Active Record Encryption), so these specs run with
# a test key and with encryption reported as configured, for this class only.
RSpec.shared_context 'with installation SMTP encryption' do
  around do |example|
    test_key = ActiveRecord::Encryption::Key.new('installation-smtp-test-key-32-by')
    key_provider = ActiveRecord::Encryption::KeyProvider.new([test_key])
    ActiveRecord::Encryption.with_encryption_context(key_provider: key_provider) { example.run }
  end

  before { allow(InstallationSmtpSettings).to receive(:encryption_available?).and_return(true) }

  def smtp_form(overrides = {})
    { address: 'mail.admin.test', port: '587', security: 'starttls', authentication: 'plain', username: 'admin-user',
      password: 'admin-secret-1', sender: 'Painel <painel@admin.test>', domain: '', verify_certificate: '1' }.merge(overrides)
  end

  def save_installation_smtp(overrides = {})
    settings = InstallationSmtpSettings.from_form(smtp_form(overrides))
    raise settings.errors.full_messages.join(', ') unless settings.save

    settings
  end
end
