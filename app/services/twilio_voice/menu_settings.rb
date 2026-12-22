# "Menu de atendimento" of one "Ligação (Twilio)" inbox (channel_twilio_voice.menu_settings). Off by default:
# without a menu the inbox works as before (AI first when it is on, or rings the agents).
#
#   settings = TwilioVoice::MenuSettings.new(channel.menu_settings)
#   settings.menu_id              # the menu (TwilioVoiceMenu) that answers; nil = off
#   settings.after_hours          # outside the working hours of the inbox (Inbox#out_of_office?):
#                                 #   same     the same menu
#                                 #   menu     another menu (after_hours_menu_id)
#                                 #   message  says after_hours_message and hangs up (the call counts as missed)
#   settings.no_answer            # nobody picked up a call that went through the menu, after ring_seconds:
#                                 #   missed     the usual "nobody can answer" message (default)
#                                 #   voicemail  the customer leaves a recorded message (no_answer_message before the beep)
#
# With a menu on, the menu answers first and the AI only talks when a key sends the call to it.
class TwilioVoice::MenuSettings
  AFTER_HOURS = %w[same menu message].freeze
  NO_ANSWER = %w[missed voicemail].freeze
  MAX_MESSAGE = 500
  DEFAULTS = { 'menu_id' => nil, 'after_hours' => 'same', 'after_hours_menu_id' => nil, 'after_hours_message' => '',
               'no_answer' => 'missed', 'no_answer_message' => '' }.freeze
  KEYS = DEFAULTS.keys.freeze

  def self.normalize(raw)
    raw = raw.respond_to?(:to_unsafe_h) ? raw.to_unsafe_h : raw.to_h
    raw = raw.stringify_keys.slice(*KEYS)
    after_hours = raw['after_hours'].presence_in(AFTER_HOURS) || DEFAULTS['after_hours']
    no_answer = raw['no_answer'].presence_in(NO_ANSWER) || DEFAULTS['no_answer']
    DEFAULTS.merge(
      'menu_id' => raw['menu_id'].presence&.to_i,
      'after_hours' => after_hours,
      'after_hours_menu_id' => after_hours == 'menu' ? raw['after_hours_menu_id'].presence&.to_i : nil,
      'after_hours_message' => text(raw['after_hours_message'], after_hours == 'message'),
      'no_answer' => no_answer,
      'no_answer_message' => text(raw['no_answer_message'], no_answer == 'voicemail')
    )
  end

  def self.text(value, kept)
    kept ? value.to_s.squish.first(MAX_MESSAGE) : ''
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

  def no_answer
    @values['no_answer']
  end

  def no_answer_message
    @values['no_answer_message']
  end

  def voicemail_on_no_answer?
    enabled? && no_answer == 'voicemail'
  end

  def menu_ids
    [menu_id, after_hours_menu_id].compact
  end
end
