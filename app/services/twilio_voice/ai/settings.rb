# "Atendimento por voz com IA" of one "Ligação (Twilio)" inbox (channel_twilio_voice.ai_voice_settings).
# Off by default: the inbox rings the agents as before. On, an AI agent of the account answers
# the call first (TwilioVoice::Ai::Setup) and passes it to the agents' queue when it must.
#
#   settings = TwilioVoice::Ai::Settings.new(channel.ai_voice_settings)
#   settings.enabled? settings.agent_id settings.model settings.voice settings.greeting
#   settings.max_seconds settings.max_cost_cents
#   settings.take_message?   # nobody picks up the call the AI passed on: the AI comes back to take a message
#
# Values outside the lists or ranges fall back to the default, so a bad save never breaks a call.
class TwilioVoice::Ai::Settings
  # OpenAI Realtime models with a price in TwilioVoice::Ai::Pricing (the mini one is the default).
  MODELS = %w[gpt-realtime-2.1-mini gpt-realtime-2.1].freeze
  # Voices of the OpenAI Realtime API; marin and cedar are the recommended ones.
  VOICES = %w[marin cedar alloy ash ballad coral echo sage shimmer verse].freeze
  MAX_SECONDS = (60..900)
  MAX_COST_CENTS = (5..500)
  MAX_GREETING = 300
  DEFAULTS = {
    'enabled' => false, 'agent_id' => nil, 'model' => MODELS.first, 'voice' => VOICES.first, 'greeting' => '',
    'max_seconds' => 300, 'max_cost_cents' => 50, 'take_message' => true
  }.freeze
  KEYS = DEFAULTS.keys.freeze

  def self.normalize(raw) # rubocop:disable Metrics/AbcSize
    raw = raw.respond_to?(:to_unsafe_h) ? raw.to_unsafe_h : raw.to_h
    raw = raw.stringify_keys.slice(*KEYS)
    DEFAULTS.merge(
      'enabled' => ActiveModel::Type::Boolean.new.cast(raw['enabled']) == true,
      'agent_id' => raw['agent_id'].presence&.to_i,
      'model' => MODELS.include?(raw['model']) ? raw['model'] : DEFAULTS['model'],
      'voice' => VOICES.include?(raw['voice']) ? raw['voice'] : DEFAULTS['voice'],
      'greeting' => raw['greeting'].to_s.squish.first(MAX_GREETING),
      'max_seconds' => within(raw['max_seconds'], MAX_SECONDS, DEFAULTS['max_seconds']),
      'max_cost_cents' => within(raw['max_cost_cents'], MAX_COST_CENTS, DEFAULTS['max_cost_cents']),
      'take_message' => raw.key?('take_message') ? ActiveModel::Type::Boolean.new.cast(raw['take_message']) == true : DEFAULTS['take_message']
    )
  end

  def self.within(value, range, default)
    number = Integer(value.to_s, exception: false)
    number && range.cover?(number) ? number : default
  end

  def initialize(raw)
    @values = self.class.normalize(raw)
  end

  def to_h
    @values.dup
  end

  def enabled?
    @values['enabled']
  end

  def take_message?
    @values['take_message']
  end

  KEYS.excluding('enabled', 'take_message').each do |key|
    define_method(key) { @values[key] }
  end
end
