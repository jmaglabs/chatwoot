# "Menu de atendimento" of one "Ligação (Twilio)" inbox (channel_twilio_voice.menu_settings). Off by default:
# without a menu the inbox works as before (AI first when it is on, or rings the agents).
#
#   settings = TwilioVoice::MenuSettings.new(channel.menu_settings)
#   settings.menu_id              # the menu (TwilioVoiceMenu) that answers; nil = off
#   settings.after_hours          # outside the working hours of the inbox (Inbox#out_of_office?):
#                                 #   same     the same menu
#                                 #   menu     another menu (after_hours_menu_id)
#                                 #   message  says after_hours_message and hangs up (the call counts as missed)
#
# With a menu on, the menu answers first and the AI only talks when a key sends the call to it.
class TwilioVoice::MenuSettings
  AFTER_HOURS = %w[same menu message].freeze
  MAX_MESSAGE = 500
  DEFAULTS = { 'menu_id' => nil, 'after_hours' => 'same', 'after_hours_menu_id' => nil, 'after_hours_message' => '' }.freeze
  KEYS = DEFAULTS.keys.freeze

  def self.normalize(raw)
    raw = raw.respond_to?(:to_unsafe_h) ? raw.to_unsafe_h : raw.to_h
    raw = raw.stringify_keys.slice(*KEYS)
    after_hours = AFTER_HOURS.include?(raw['after_hours']) ? raw['after_hours'] : DEFAULTS['after_hours']
    DEFAULTS.merge(
      'menu_id' => raw['menu_id'].presence&.to_i,
      'after_hours' => after_hours,
      'after_hours_menu_id' => after_hours == 'menu' ? raw['after_hours_menu_id'].presence&.to_i : nil,
      'after_hours_message' => after_hours == 'message' ? raw['after_hours_message'].to_s.squish.first(MAX_MESSAGE) : ''
    )
  end

  def initialize(raw)
    @values = self.class.normalize(raw)
  end

  def to_h
    @values.dup
  end

  def menu_id
    @values['menu_id']
  end

  def enabled?
    menu_id.present?
  end

  def after_hours
    @values['after_hours']
  end

  def after_hours_menu_id
    @values['after_hours_menu_id']
  end

  def after_hours_message
    @values['after_hours_message']
  end

  def menu_ids
    [menu_id, after_hours_menu_id].compact
  end
end
