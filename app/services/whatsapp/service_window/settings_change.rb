# A change made in Super Admin > Settings > WhatsApp window. Refuses what Meta does not allow, instead of fixing it in
# silence, and saves the change and its history together: one never exists without the other.
#
#   change = Whatsapp::ServiceWindow::SettingsChange.new(current_super_admin, request.remote_ip)
#   change.save(values, reason: '...') # => true, or false with change.errors
class Whatsapp::ServiceWindow::SettingsChange
  Settings = Whatsapp::ServiceWindow::Settings
  Policy = Whatsapp::ServiceWindow::Policy

  HOURS = { 'standard_hours' => Policy::STANDARD_HOURS, 'free_entry_point_hours' => Policy::FREE_ENTRY_POINT_HOURS }.freeze
  SWITCH_VALUES = { '1' => true, 'true' => true, '0' => false, 'false' => false }.freeze
  # Size of the column that keeps it.
  REASON_LIMIT = 255

  # Every saved change, newest first.
  def self.history
    Audited::Audit.where(auditable_type: 'InstallationConfig', auditable_id: InstallationConfig.where(name: Settings::CONFIG_NAME).select(:id))
                  .order(id: :desc)
  end

  # { setting => name of the error in super_admin.whatsapp_service_windows.errors }
  attr_reader :errors

  def initialize(super_admin, ip)
    @super_admin = super_admin
    @ip = ip
    @errors = {}
  end

  # values: what the form sent; a setting that is not there stays as it is.
  def save(values, reason: nil)
    values = values.to_h.deep_stringify_keys
    @errors = {}
    @errors['reason'] = 'reason_too_long' if reason.to_s.strip.length > REASON_LIMIT
    write(reason) { |current| merge(current, values) }
  end

  def restore_defaults(reason: nil)
    @errors = {}
    write(reason.to_s.strip.first(REASON_LIMIT), restored: true) { Settings.normalize({}) }
  end

  def changed?
    @changed == true
  end

  private

  def write(reason, restored: false)
    ActiveRecord::Base.transaction do
      config = locked_config
      before = Settings.normalize(config.value)
      after = yield(before)
      next false if errors.any?

      changes = differences(before, after)
      @changed = changes.any?
      next true unless changed?

      config.update!(value: after, locked: true)
      AuditLogs::Recorder.whatsapp_service_window(config, @super_admin, @ip, { 'changes' => changes, 'restored' => restored },
                                                  reason.to_s.strip.presence)
      true
    end
  end

  # Locked: the generic installation config form would save the hash as plain text.
  def locked_config
    config = InstallationConfig.find_or_initialize_by(name: Settings::CONFIG_NAME)
    config.new_record? ? config : config.lock!
  end

  def merge(current, values)
    after = current.deep_dup
    Settings::SWITCHES.each { |key| read(values, key, after) { |value| SWITCH_VALUES[value] } }
    HOURS.each { |key, range| read(values, key, after) { |value| hours(value, range) } }
    read(values, 'missing_time', after) { |value| value.presence_in(Settings::MISSING_TIME_CHOICES) }
    after['events'].merge!(events(values['events'].to_h))
    after
  end

  def read(values, key, after)
    return unless values.key?(key)

    value = yield(values[key].to_s.strip)
    value.nil? ? @errors[key] = "#{key}_invalid" : after[key] = value
  end

  def hours(value, range)
    number = Integer(value, 10, exception: false)
    number if range.cover?(number)
  end

  # The screen does not offer what Meta blocks; a request made by hand is refused here.
  def events(values)
    values.each_with_object({}) do |(type, choice), chosen|
      if Policy::CONFIGURABLE_EVENTS.include?(type) && Settings::EVENT_CHOICES.key?(choice)
        chosen[type] = Settings::EVENT_CHOICES[choice]
      elsif !Policy::EVENTS.key?(type) || choice != Settings.new.event_choice(type)
        @errors["events.#{type}"] = 'event_blocked'
      end
    end
  end

  # [{ 'setting' => 'standard_hours', 'from' => 24, 'to' => 12 }]
  def differences(before, after)
    flat_before = flatten(before)
    flatten(after).filter_map do |setting, value|
      { 'setting' => setting, 'from' => flat_before[setting], 'to' => value } if flat_before[setting] != value
    end
  end

  def flatten(values)
    events = values['events'].to_h { |type, actions| ["events.#{type}", Settings::EVENT_CHOICES.key(actions)] }
    values.except('events').merge(events)
  end
end
