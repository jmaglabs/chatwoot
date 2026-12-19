require 'rails_helper'

RSpec.describe Internal::DatabaseBackupRestoreCheckJob do
  let(:service) { instance_double(DatabaseBackups::RestoreCheck) }

  around do |example|
    with_modified_env('STORAGE_BUCKET_NAME' => 'attachments', 'STORAGE_ACCESS_KEY_ID' => 'id',
                      'STORAGE_SECRET_ACCESS_KEY' => 'secret', 'DB_BACKUP_ENABLED' => nil) { example.run }
  end

  before do
    create(:super_admin)
    allow(DatabaseBackups::RestoreCheck).to receive(:new).and_return(service)
  end

  it 'records a passed check' do
    allow(service).to receive(:perform)
      .and_return(DatabaseBackups::RestoreCheck::Result.new(key: 'db-backups/x.dump', bytes: 10, tables: 90, live_tables: 90))

    described_class.perform_now

    status = DatabaseBackups::Status.read
    expect(status.restore_state).to eq('ok')
    expect(status.restore_check).to include('tables' => 90, 'live_tables' => 90)
  end

  it 'records a failed check and warns the Super Admins' do
    allow(service).to receive(:perform).and_raise(DatabaseBackups::RestoreCheck::Error, 'Nenhuma cópia encontrada no bucket.')

    expect { described_class.perform_now }.to have_enqueued_mail(DatabaseBackupMailer, :failure)

    expect(DatabaseBackups::Status.read.restore_state).to eq('failed')
  end
end
