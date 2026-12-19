require 'rails_helper'

RSpec.describe 'Super Admin Instance status', type: :request do
  let(:super_admin) { create(:super_admin) }

  describe 'GET /super_admin/instance_status' do
    context 'when it is an unauthenticated super admin' do
      it 'returns unauthorized' do
        get '/super_admin/instance_status'
        expect(response).to have_http_status(:redirect)
      end
    end

    context 'when it is an authenticated super admin' do
      it 'shows the instance_status page' do
        sign_in(super_admin, scope: :super_admin)
        get '/super_admin/instance_status'
        expect(response).to have_http_status(:success)
        expect(response.body).to include('Chatwoot version')
        expect(response.body).to include(GIT_HASH)
      end
    end
  end

  describe 'off-site database copy' do
    let(:storage) do
      { 'STORAGE_BUCKET_NAME' => 'attachments', 'STORAGE_ACCESS_KEY_ID' => 'id', 'STORAGE_SECRET_ACCESS_KEY' => 'secret',
        'DB_BACKUP_ENABLED' => nil }
    end

    around { |example| with_modified_env(storage) { example.run } }

    before { sign_in(super_admin, scope: :super_admin) }

    it 'shows the last copy and the buttons' do
      DatabaseBackups::Status.record('backup', last_success_at: Time.current.iso8601, key: 'db-backups/2027/01/20/copy.dump',
                                               size: 2048, tables: 42)

      get '/super_admin/instance_status'

      expect(response.body).to include('data-database-backup="ok"')
      expect(response.body).to include('db-backups/2027/01/20/copy.dump')
      expect(response.body).to include('/super_admin/instance_status/run_database_backup')
    end

    it 'shows a failed copy' do
      DatabaseBackups::Status.record('backup', last_failure_at: Time.current.iso8601, error: 'PgTools::Error: pg_dump falhou')

      get '/super_admin/instance_status'

      expect(response.body).to include('data-database-backup="failed"')
      expect(response.body).to include('pg_dump falhou')
    end

    it 'shows a copy older than a day as late' do
      DatabaseBackups::Status.record('backup', last_success_at: 2.days.ago.iso8601)

      get '/super_admin/instance_status'

      expect(response.body).to include('data-database-backup="stale"')
    end

    it 'queues the copy and the check on request' do
      expect { post '/super_admin/instance_status/run_database_backup' }
        .to have_enqueued_job(Internal::DatabaseOffsiteBackupJob)
      expect(response).to redirect_to('/super_admin/instance_status')

      expect { post '/super_admin/instance_status/run_database_restore_check' }
        .to have_enqueued_job(Internal::DatabaseBackupRestoreCheckJob)
    end

    it 'shows the copy as off and refuses to queue it without a bucket' do
      with_modified_env('STORAGE_BUCKET_NAME' => nil) do
        get '/super_admin/instance_status'
        expect(response.body).to include('data-database-backup="disabled"')
        expect(response.body).not_to include('run_database_backup')

        expect { post '/super_admin/instance_status/run_database_backup' }
          .not_to have_enqueued_job(Internal::DatabaseOffsiteBackupJob)
      end
    end
  end
end
