class SuperAdmin::InstanceStatusesController < SuperAdmin::ApplicationController
  def show
    @metrics = {}
    chatwoot_version
    sha
    postgres_status
    redis_metrics
    chatwoot_edition
    instance_meta
    database_backup
  end

  # Off-site database copy: run the copy or its check now, without waiting for the schedule.
  def run_database_backup
    enqueue_database_job(Internal::DatabaseOffsiteBackupJob)
  end

  def run_database_restore_check
    enqueue_database_job(Internal::DatabaseBackupRestoreCheckJob)
  end

  private

  def database_backup
    settings = DatabaseBackups::Settings.new
    @database_backup = { enabled: settings.enabled?, retention_days: settings.retention_days,
                         status: DatabaseBackups::Status.read }
  end

  def enqueue_database_job(job)
    unless DatabaseBackups::Settings.new.enabled?
      return redirect_to(super_admin_instance_status_path, alert: t('database_backups.super_admin.not_configured'))
    end

    job.perform_later
    redirect_to super_admin_instance_status_path, notice: t('database_backups.super_admin.queued')
  end

  def chatwoot_edition
    @metrics['Chatwoot edition'] = 'Community'
  end

  def instance_meta
    migrations_paths = ActiveRecord::Migrator.migrations_paths
    migrations_context = ActiveRecord::MigrationContext.new(migrations_paths)
    @metrics['Database Migrations'] = migrations_context.needs_migration? ? 'pending' : 'completed'
  end

  def chatwoot_version
    @metrics['Chatwoot version'] = Chatwoot.config[:version]
  end

  def sha
    @metrics['Git SHA'] = GIT_HASH
  end

  def postgres_status
    @metrics['Postgres alive'] = if ActiveRecord::Base.connection.active?
                                   'true'
                                 else
                                   'false'
                                 end
  end

  def redis_metrics
    r = Redis.new(Redis::Config.app)
    if r.ping == 'PONG'
      redis_server = r.info
      @metrics['Redis alive'] = 'true'
      @metrics['Redis version'] = redis_server['redis_version']
      @metrics['Redis number of connected clients'] = redis_server['connected_clients']
      @metrics["Redis 'maxclients' setting"] = redis_server['maxclients']
      @metrics['Redis memory used'] = redis_server['used_memory_human']
      @metrics['Redis memory peak'] = redis_server['used_memory_peak_human']
      @metrics['Redis total memory available'] = redis_server['total_system_memory_human']
      @metrics["Redis 'maxmemory' setting"] = redis_server['maxmemory']
      @metrics["Redis 'maxmemory_policy' setting"] = redis_server['maxmemory_policy']
    end
  rescue Redis::CannotConnectError
    @metrics['Redis alive'] = false
  end
end
