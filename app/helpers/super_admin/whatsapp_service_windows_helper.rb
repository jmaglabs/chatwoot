# Super Admin > Settings > WhatsApp window: its links and the words for each rule, choice and event.
module SuperAdmin::WhatsappServiceWindowsHelper
  SERVICE_WINDOW_ICON = 'i-lucide-timer'.freeze
  SERVICE_WINDOW_SCOPE = 'super_admin.whatsapp_service_windows'.freeze
  EFFECT_TONES = { 'opened' => :success, 'renewed' => :success, 'none' => :neutral }.freeze
  UNANSWERED_YET = %w[ringing accepting dialing].freeze
  POLICY_TONES = { 'required' => :info, 'allowed' => :success, 'not_allowed' => :neutral, 'not_confirmed' => :warning }.freeze

  def whatsapp_service_window_nav_item(group_key)
    { label: window_text('menu'), url: super_admin_whatsapp_service_window_path, group: (t(group_key) if group_key), icon: SERVICE_WINDOW_ICON,
      active: controller_name == 'whatsapp_service_windows' }
  end

  def whatsapp_service_window_overview_card
    { 'name' => window_text('menu'), 'description' => window_text('card'), 'icon' => SERVICE_WINDOW_ICON }
  end

  def window_text(key, **)
    t("#{SERVICE_WINDOW_SCOPE}.#{key}", **)
  end

  def window_time(time)
    time ? l(time.utc, format: t('super_admin.webhook_audits.timestamp_format')) : window_text('empty_value')
  end

  # What Meta says about the event: required, allowed, not_allowed or not_confirmed.
  def window_policy_status(event_type)
    rule = Whatsapp::ServiceWindow::Policy.rule(event_type)
    return rule[:locked] ? 'required' : 'allowed' if rule[:allowed]

    rule[:basis] == :confirmed ? 'not_allowed' : 'not_confirmed'
  end

  def window_policy_badge(event_type)
    status = window_policy_status(event_type)
    render 'badge', label: window_text("policy.#{status}"), tone: POLICY_TONES.fetch(status)
  end

  def window_choice_options
    Whatsapp::ServiceWindow::Settings::EVENT_CHOICES.keys.map { |choice| [window_text("choices.#{choice}"), choice] }
  end

  def window_effect_badge(event)
    render 'badge', label: window_text("effects.#{event.effect}"), tone: EFFECT_TONES.fetch(event.effect)
  end

  # While it rings nobody knows yet if it will be answered.
  def window_event_name(event)
    window_text("events.#{UNANSWERED_YET.include?(event.status) ? 'call_ringing' : event.event_type}")
  end

  # Which rule decided, in words. The reason is a code so that the text can change without touching old events.
  def window_reason(event)
    return window_text('reasons.rule', event: window_text("events.#{event.event_type}").downcase) if event.reason.start_with?('rule_')

    window_text("reasons.#{event.reason}")
  end

  def window_setting_name(setting)
    type = setting.delete_prefix('events.')
    type == setting ? window_text("fields.#{setting}.label") : window_text('history.event', event: window_text("events.#{type}"))
  end

  def window_setting_value(setting, value)
    case setting
    when 'standard_hours', 'free_entry_point_hours' then window_text('hours', count: value)
    when 'missing_time' then window_text("missing_time.#{value}")
    when /\Aevents\./ then window_text("choices.#{value}")
    else window_text(value ? 'switched_on' : 'switched_off')
    end
  end
end
