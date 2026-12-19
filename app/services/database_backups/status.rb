# Last result of the off-site database copy and of the monthly restore check, shown in
# Super Admin > Saúde da instância. Kept in installation_configs, so it survives restarts.
class DatabaseBackups::Status
  CONFIG_NAME = 'DB_OFFSITE_BACKUP_STATUS'.freeze
  # A daily copy older than this means the job did not run or kept failing.
  STALE_AFTER = 26.hours
  KINDS = %w[backup restore_check prune].freeze

  def self.read
    new(InstallationConfig.find_by(name: CONFIG_NAME)&.value || {})
  end

  def self.record(kind, **attributes)
    raise ArgumentError, "kind #{kind}" unless KINDS.include?(kind.to_s)

    config = InstallationConfig.find_or_initialize_by(name: CONFIG_NAME)
    data = (config.value || {}).deep_stringify_keys
    data[kind.to_s] = (data[kind.to_s] || {}).merge(attributes.deep_stringify_keys)
    config.value = data
    config.locked = true
    config.save!
    new(data)
  end

  def initialize(data)
    @data = data.to_h.deep_stringify_keys
  end

  def backup = @data['backup'] || {}
  def restore_check = @data['restore_check'] || {}
  def prune = @data['prune'] || {}

  def last_success_at = time(backup['last_success_at'])
  def last_failure_at = time(backup['last_failure_at'])
  def restore_checked_at = time(restore_check['last_run_at'])

  # ok, failed, stale or never
  def state(now: Time.current)
    return 'never' if last_success_at.nil? && last_failure_at.nil?
    return 'failed' if last_failure_at && (last_success_at.nil? || last_failure_at > last_success_at)
    return 'stale' if last_success_at < now - STALE_AFTER

    'ok'
  end

  def restore_state
    return 'never' if restore_checked_at.nil?

    restore_check['ok'] ? 'ok' : 'failed'
  end

  private

  def time(value)
    Time.zone.parse(value.to_s) if value.present?
  rescue ArgumentError
    nil
  end
end
