# Where the daily off-site copy of the database goes (JMAG Labs).
#
# By default it reuses the S3 bucket of the attachments (STORAGE_*), in its own folder
# (DB_BACKUP_PREFIX, "db-backups" by default). Each STORAGE_* value can be replaced by a
# DB_BACKUP_* one, to send the copies to a separate bucket or with a separate key.
#
# DB_BACKUP_ENABLED=false turns it off. Without a bucket and a key it does nothing.
class DatabaseBackups::Settings
  DEFAULT_PREFIX = 'db-backups'.freeze
  DEFAULT_RETENTION_DAYS = 30
  # Fewer days than this would leave too little history, so the value is raised to it.
  MIN_RETENTION_DAYS = 7
  # Only a plain folder name: deletions must never reach other files of the bucket.
  PREFIX_FORMAT = /\A[a-z0-9][a-z0-9_-]{0,62}\z/

  def bucket = value('BUCKET_NAME')
  def access_key_id = value('ACCESS_KEY_ID')
  def secret_access_key = value('SECRET_ACCESS_KEY')
  def region = value('REGION').presence || 'us-east-1'
  def endpoint = value('ENDPOINT')

  def force_path_style
    ActiveModel::Type::Boolean.new.cast(value('FORCE_PATH_STYLE')) || false
  end

  def prefix
    candidate = ENV.fetch('DB_BACKUP_PREFIX', '').strip.presence || DEFAULT_PREFIX
    candidate.match?(PREFIX_FORMAT) ? candidate : DEFAULT_PREFIX
  end

  def retention_days
    days = ENV.fetch('DB_BACKUP_RETENTION_DAYS', '').strip
    days = days.match?(/\A\d+\z/) ? days.to_i : DEFAULT_RETENTION_DAYS
    [days, MIN_RETENTION_DAYS].max
  end

  def enabled?
    switch = ENV.fetch('DB_BACKUP_ENABLED', '').strip
    return false if switch.present? && !ActiveModel::Type::Boolean.new.cast(switch)

    configured?
  end

  def configured?
    [bucket, access_key_id, secret_access_key].all?(&:present?)
  end

  def s3_client
    options = {
      access_key_id: access_key_id,
      secret_access_key: secret_access_key,
      region: region,
      force_path_style: force_path_style,
      # S3-compatible services (Backblaze) reject the newer default checksums; the copy sends its own MD5.
      request_checksum_calculation: 'when_required',
      response_checksum_validation: 'when_required'
    }
    options[:endpoint] = endpoint if endpoint.present?
    Aws::S3::Client.new(options)
  end

  private

  def value(name)
    ENV.fetch("DB_BACKUP_#{name}", '').strip.presence || ENV.fetch("STORAGE_#{name}", '').strip.presence
  end
end
