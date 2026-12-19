# The choices of the Super Admin for the WhatsApp service window. One InstallationConfig row, read through the
# GlobalConfig cache, so a change is valid at once and without a restart.
#
# Whatever is saved passes through Policy again on every read: a value past Meta's limits (an edit in the database,
# an old version of this screen) never takes effect.
class Whatsapp::ServiceWindow::Settings
  CONFIG_NAME = 'WHATSAPP_SERVICE_WINDOW_SETTINGS'.freeze
  # What to do when Meta sends an event without its time.
  MISSING_TIME_CHOICES = %w[use_received_time ignore_event].freeze
  SWITCHES = %w[automatic_control free_entry_point_enabled call_events_enabled show_window_info].freeze
  # What an event can do, as the screen offers it.
  EVENT_CHOICES = {
    'opens_and_renews' => { 'opens' => true, 'renews' => true },
    'opens' => { 'opens' => true, 'renews' => false },
    'renews' => { 'opens' => false, 'renews' => true },
    'none' => { 'opens' => false, 'renews' => false }
  }.freeze
  DEFAULTS = {
    'automatic_control' => true,
    'standard_hours' => 24,
    'free_entry_point_enabled' => true,
    'free_entry_point_hours' => 72,
    'call_events_enabled' => true,
    'show_window_info' => true,
    'missing_time' => 'use_received_time',
    'events' => Whatsapp::ServiceWindow::Policy::CONFIGURABLE_EVENTS.index_with { { 'opens' => true, 'renews' => true } }
  }.freeze

  class << self
    def current
      new(GlobalConfig.get_value(CONFIG_NAME))
    end

    # Every option, always inside Meta's limits.
    def normalize(values)
      values = values.to_h.deep_stringify_keys
      switches = SWITCHES.index_with { |key| boolean(values[key], DEFAULTS[key]) }
      switches.merge(
        'standard_hours' => hours(values, 'standard_hours', Whatsapp::ServiceWindow::Policy::STANDARD_HOURS),
        'free_entry_point_hours' => hours(values, 'free_entry_point_hours', Whatsapp::ServiceWindow::Policy::FREE_ENTRY_POINT_HOURS),
        'missing_time' => MISSING_TIME_CHOICES.include?(values['missing_time']) ? values['missing_time'] : DEFAULTS['missing_time'],
        'events' => events(values['events'])
      )
    end

    private

    def boolean(value, default)
      value.nil? ? default : ActiveModel::Type::Boolean.new.cast(value) == true
    end

    def hours(values, key, range)
      value = Integer(values[key].to_s, exception: false)
      range.cover?(value) ? value : DEFAULTS[key]
    end

    def events(values)
      values = values.to_h
      DEFAULTS['events'].to_h do |type, default|
        chosen = values[type].to_h
        [type, default.to_h { |action, on| [action, boolean(chosen[action], on)] }]
      end
    end
  end

  attr_reader :values

  def initialize(values = nil)
    @values = self.class.normalize(values)
  end

  SWITCHES.each do |key|
    define_method("#{key}?") { values[key] }
  end

  def standard_duration
    values['standard_hours'].hours
  end

  def free_entry_point_duration
    values['free_entry_point_hours'].hours
  end

  def ignore_events_without_time?
    values['missing_time'] == 'ignore_event'
  end

  # action: 'opens' (the window was closed) or 'renews' (it was open).
  def applies?(event_type, action)
    return false unless Whatsapp::ServiceWindow::Policy.allowed?(event_type)
    return true if Whatsapp::ServiceWindow::Policy.locked?(event_type)

    call_events_enabled? && values.dig('events', event_type, action)
  end

  # What was chosen for the event, and what Meta's rule fixes for the locked ones.
  def event_choice(event_type)
    return Whatsapp::ServiceWindow::Policy.allowed?(event_type) ? 'opens_and_renews' : 'none' if Whatsapp::ServiceWindow::Policy.locked?(event_type)

    EVENT_CHOICES.key(values['events'][event_type])
  end

  # What the system really does with the event now, after the general switches and Meta's rule.
  # Without the automatic control only the last message of the customer counts, as before this feature.
  def effective_choice(event_type)
    return event_choice(event_type) if event_type == 'customer_message'
    return 'none' unless automatic_control?

    EVENT_CHOICES.key(%w[opens renews].index_with { |action| applies?(event_type, action) })
  end
end
