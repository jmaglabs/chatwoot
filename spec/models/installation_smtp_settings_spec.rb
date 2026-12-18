require 'rails_helper'

RSpec.describe InstallationSmtpSettings do
  include_context 'with installation SMTP encryption'

  let(:stored) { InstallationConfig.find_by(name: 'SMTP_SETTINGS') }

  describe '#save' do
    it 'keeps the password only encrypted, in a row the generic editor does not list' do
      save_installation_smtp

      expect(stored.serialized_value.to_json).not_to include('admin-secret-1')
      expect(InstallationConfig.connection.select_value("SELECT serialized_value::text FROM installation_configs WHERE name = 'SMTP_SETTINGS'"))
        .not_to include('admin-secret-1')
      expect(GlobalConfig.get_value('SMTP_SETTINGS').to_json).not_to include('admin-secret-1')
      expect(InstallationConfig.editable).not_to include(stored)
      expect(described_class.current.password).to eq('admin-secret-1')
    end

    it 'refuses a password when the installation has no encryption keys' do
      allow(described_class).to receive(:encryption_available?).and_return(false)
      settings = described_class.from_form(smtp_form)

      expect(settings.save).to be(false)
      expect(settings.errors[:password]).to eq([I18n.t('super_admin.smtp.errors.encryption_missing')])
      expect(stored).to be_nil
    end

    it 'saves a server without login and drops the user and the password' do
      allow(described_class).to receive(:encryption_available?).and_return(false)
      save_installation_smtp(authentication: 'none')

      expect(stored.value.keys).not_to include('username', 'encrypted_password')
      expect(described_class.current.delivery_settings).to include(user_name: nil, password: nil, authentication: nil)
    end

    it 'does not show the password when inspected' do
      expect(save_installation_smtp.inspect).not_to include('admin-secret-1')
    end
  end

  describe 'a blank password' do
    before { save_installation_smtp }

    it 'keeps the saved one for the same server' do
      save_installation_smtp(password: '', address: 'MAIL.admin.test', port: '465', security: 'ssl')

      expect(described_class.current).to have_attributes(password: 'admin-secret-1', port: 465)
    end

    it 'is refused for another server' do
      settings = described_class.from_form(smtp_form(password: '', address: 'mail.other.test'))

      expect(settings).to be_invalid
      expect(settings.errors[:password]).to eq([I18n.t('super_admin.smtp.errors.password_other_server')])
      expect(settings.password).to be_nil
    end

    it 'asks to type it again when the saved one cannot be read' do
      stored.update!(value: stored.value.merge('encrypted_password' => 'not-a-valid-message'))
      settings = described_class.from_form(smtp_form(password: ''))

      expect(settings).to be_invalid
      expect(settings.errors[:password]).to eq([I18n.t('super_admin.smtp.errors.password_unreadable')])
      expect { described_class.current.delivery_settings }.to raise_error(described_class::UnreadablePasswordError)
    end
  end

  describe 'validation' do
    it 'does not choose security or authentication for the user' do
      settings = described_class.from_form(address: 'mail.admin.test', port: '587', sender: 'a@admin.test')

      expect(settings).to be_invalid
      expect(settings.errors.attribute_names).to contain_exactly(:security, :authentication)
    end

    it 'refuses bad values' do
      {
        address: ['https://mail.admin.test', 'mail.admin.test:587', "mail.admin.test\r\nX", ''], port: ['0', '70000', 'abc', ''],
        username: [' '], password: [''], security: ['tls'], domain: ['admin.test/x'],
        sender: ['no-address', 'a@admin.test, b@admin.test', "a@admin.test\r\nBcc: c@admin.test"]
      }.each do |name, values|
        values.each do |value|
          settings = described_class.from_form(smtp_form(name => value))
          settings.valid?
          expect(settings.errors.attribute_names).to eq([name]), "#{name}=#{value.inspect}: #{settings.errors.to_hash}"
        end
      end
    end

    it 'needs a sender only when the stack has none' do
      with_modified_env(MAILER_SENDER_EMAIL: nil) { expect(described_class.from_form(smtp_form(sender: ''))).to be_invalid }
      with_modified_env(MAILER_SENDER_EMAIL: 'Stack <stack@env.test>') do
        settings = save_installation_smtp(sender: '')
        expect(settings.effective_sender).to eq('Stack <stack@env.test>')
        expect(described_class.sender).to eq('Stack <stack@env.test>')
      end
    end
  end

  describe '#delivery_settings' do
    it 'requires the chosen security, without falling back to plain text' do
      { 'starttls' => [false, true], 'ssl' => [true, false], 'none' => [false, false] }.each do |security, (tls, starttls)|
        settings = described_class.from_form(smtp_form(security: security)).delivery_settings
        expect(settings).to include(tls: tls, enable_starttls: starttls, enable_starttls_auto: false, openssl_verify_mode: 'peer')
      end
    end

    it 'introduces itself with the domain, else with the one of the sender' do
      expect(described_class.from_form(smtp_form).delivery_settings).to include(domain: 'admin.test')
      expect(described_class.from_form(smtp_form(domain: 'helo.test')).delivery_settings).to include(domain: 'helo.test')
    end
  end

  describe '.source' do
    it 'is Super Admin, then the stack, then none' do
      with_modified_env(SMTP_ADDRESS: 'mail.env.test') do
        expect { save_installation_smtp }.to change(described_class, :source).from(:stack).to(:super_admin)
        expect { described_class.clear! }.to change(described_class, :source).to(:stack)
      end
      with_modified_env(SMTP_ADDRESS: nil) { expect(described_class.source).to eq(:none) }
    end
  end
end
