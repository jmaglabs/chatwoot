# Daily off-site copy of the database (config/schedule.yml, 07:00 UTC). See DatabaseBackups::OffsiteBackup.
# Records the result for Super Admin > Saúde da instância and warns the Super Admins on failure.
class Internal::DatabaseOffsiteBackupJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform
    settings = DatabaseBackups::Settings.new
    return unless settings.enabled?

    started_at = Time.current
    record_success(DatabaseBackups::OffsiteBackup.new(settings: settings).perform, started_at)
  rescue StandardError => e
    record_failure(e, started_at || Time.current)
  end

  private

  def record_success(result, started_at)
    Rails.logger.info "[database_backup] copy sent: #{result.key} (#{result.bytes} bytes, #{result.tables} tables, " \
                      "#{result.pruned} old removed)"
    DatabaseBackups::Status.record('backup', last_run_at: started_at.iso8601, last_success_at: Time.current.iso8601,
                                             key: result.key, size: result.bytes, tables: result.tables,
                                             pruned: result.pruned, prune_error: result.prune_error, error: nil)
    report_prune_failure(result.prune_error) if result.prune_error
  end

  def report_prune_failure(message)
    Rails.logger.warn "[database_backup] copy sent, cleanup failed: #{message}"
    DatabaseBackups::Alert.failure!('prune', message)
  end

  def record_failure(error, started_at)
    message = "#{error.class.name.demodulize}: #{error.message}".squish.truncate(300)
    Rails.logger.error "[database_backup] copy failed: #{message}"
    DatabaseBackups::Status.record('backup', last_run_at: started_at.iso8601, last_failure_at: Time.current.iso8601, error: message)
    DatabaseBackups::Alert.failure!('backup', message)
  end
end
