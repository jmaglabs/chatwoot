require 'rails_helper'
require Rails.root.join 'spec/mailers/administrator_notifications/shared/smtp_config_shared.rb'

RSpec.describe DatabaseBackupMailer do
  include_context 'with smtp config'

  let(:mail) { described_class.failure(['admin@example.com'], 'backup', 'Error: pg_dump falhou <script>').message }

  it 'tells the Super Admins why the copy failed, in Portuguese' do
    I18n.with_locale(:pt_BR) do
      allow(I18n).to receive(:default_locale).and_return(:pt_BR)

      expect(mail.to).to eq(['admin@example.com'])
      expect(mail.subject).to include('A cópia diária do banco falhou')
      expect(mail.body.encoded).to include('pg_dump falhou')
      expect(mail.body.encoded).not_to include('<script>')
      expect(mail.body.encoded).to include('/super_admin/instance_status')
    end
  end

  it 'has a subject for the monthly check' do
    message = described_class.failure(['admin@example.com'], 'restore_check', 'x').message

    expect(message.subject).to include('monthly')
  end

  it 'says the copy is safe when only the cleanup failed' do
    message = described_class.failure(['admin@example.com'], 'prune', 'AccessDenied').message

    expect(message.subject).to include('cleanup')
    expect(message.body.encoded).to include('Nothing was lost')
  end

  it 'does not send without SMTP' do
    with_modified_env('SMTP_ADDRESS' => nil) do
      expect(mail).to be_a(ActionMailer::Base::NullMail)
    end
  end
end
