require 'rails_helper'

RSpec.describe Internal::DatabaseOffsiteBackupJob do
  let(:result) { DatabaseBackups::OffsiteBackup::Result.new(key: 'db-backups/2027/01/20/x.dump', bytes: 1234, tables: 42, pruned: 1) }
  let(:service) { instance_double(DatabaseBackups::OffsiteBackup) }
  let!(:super_admin) { create(:super_admin) }

  around do |example|
    with_modified_env('STORAGE_BUCKET_NAME' => 'attachments', 'STORAGE_ACCESS_KEY_ID' => 'id',
                      'STORAGE_SECRET_ACCESS_KEY' => 'secret', 'DB_BACKUP_ENABLED' => nil) { example.run }
  end

  before { allow(DatabaseBackups::OffsiteBackup).to receive(:new).and_return(service) }

  it 'is scheduled every day at 07:00 UTC, outside the maintenance window' do
    schedule = YAML.safe_load(ERB.new(Rails.root.join('config/schedule.yml').read).result)

    expect(schedule['database_offsite_backup_job']).to include('cron' => '0 7 * * *', 'class' => described_class.name)
    expect(schedule['database_backup_restore_check_job']).to include('cron' => '30 7 1 * *')
  end

  it 'records the copy for Super Admin' do
    allow(service).to receive(:perform).and_return(result)

    described_class.perform_now

    status = DatabaseBackups::Status.read
    expect(status.state).to eq('ok')
    expect(status.backup).to include('key' => result.key, 'size' => 1234, 'tables' => 42, 'pruned' => 1, 'error' => nil)
  end

  it 'records the failure and e-mails the Super Admins once a day' do
    allow(service).to receive(:perform).and_raise(DatabaseBackups::PgTools::Error, 'pg_dump falhou: sem conexão')
    tracker = instance_double(ChatwootExceptionTracker, capture_exception: true)
    allow(ChatwootExceptionTracker).to receive(:new).and_return(tracker)

    expect { 2.times { described_class.perform_now } }
      .to have_enqueued_mail(DatabaseBackupMailer, :failure).with([super_admin.email], 'backup', a_string_including('sem conexão')).once

    status = DatabaseBackups::Status.read
    expect(status.state).to eq('failed')
    expect(status.backup['error']).to include('pg_dump falhou')
    expect(tracker).to have_received(:capture_exception).twice
  end

  it 'keeps the copy ok and warns apart when only the cleanup failed' do
    result.pruned = nil
    result.prune_error = 'AccessDenied: sem permissão para apagar'
    allow(service).to receive(:perform).and_return(result)

    expect { described_class.perform_now }
      .to have_enqueued_mail(DatabaseBackupMailer, :failure).with([super_admin.email], 'prune', a_string_including('sem permissão'))

    status = DatabaseBackups::Status.read
    expect(status.state).to eq('ok')
    expect(status.backup).to include('key' => result.key, 'prune_error' => a_string_including('sem permissão'))
  end

  it 'turns back to ok after a later success' do
    allow(service).to receive(:perform).and_raise(DatabaseBackups::PgTools::Error, 'falhou')
    described_class.perform_now
    allow(service).to receive(:perform).and_return(result)

    travel 1.minute do
      described_class.perform_now
    end

    expect(DatabaseBackups::Status.read.state).to eq('ok')
  end

  it 'does nothing when the copy is off' do
    with_modified_env('DB_BACKUP_ENABLED' => 'false') { described_class.perform_now }

    expect(DatabaseBackups::OffsiteBackup).not_to have_received(:new)
    expect(DatabaseBackups::Status.read.state).to eq('never')
  end
end
