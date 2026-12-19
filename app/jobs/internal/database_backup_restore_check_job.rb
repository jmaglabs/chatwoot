# Monthly check of the newest off-site database copy (config/schedule.yml, day 1 at 07:30 UTC).
# See DatabaseBackups::RestoreCheck. Never restores into a database.
class Internal::DatabaseBackupRestoreCheckJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform
    settings = DatabaseBackups::Settings.new
    return unless settings.enabled?

    record_success(DatabaseBackups::RestoreCheck.new(settings: settings).perform)
  rescue StandardError => e
    record_failure(e)
  end

  private

  def record_success(result)
    Rails.logger.info "[database_backup] restore check passed: #{result.key} (#{result.tables}/#{result.live_tables} tables)"
    DatabaseBackups::Status.record('restore_check', last_run_at: Time.current.iso8601, ok: true, key: result.key,
                                                    size: result.bytes, tables: result.tables,
                                                    live_tables: result.live_tables, error: nil)
  end

  def record_failure(error)
    message = "#{error.class.name.demodulize}: #{error.message}".squish.truncate(300)
    Rails.logger.error "[database_backup] restore check failed: #{message}"
    DatabaseBackups::Status.record('restore_check', last_run_at: Time.current.iso8601, ok: false, error: message)
    DatabaseBackups::Alert.failure!('restore_check', message)
  end
end
