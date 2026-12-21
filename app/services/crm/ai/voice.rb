# Respostas em áudio of the AI agents (Agente de IA > Configuração > Respostas em áudio).
#
# An agent may answer with a voice message when the customer sent an audio
# ('when_audio') or always ('always'), with a voice of a service the account
# has a key of: ElevenLabs (CrmAiVoiceKey, Configurações da IA > Vozes) or
# OpenAI (the key of Provedores, without an address of its own). The text stays
# in the conversation for the team (Crm::AiAgents::VoiceReply).
#
# A new service: one class in voice/ with #speak, #voices and #test_connection,
# one line in PROVIDERS, its price in PRICES and its name on the screen.
module Crm::Ai::Voice
  # Order of the screen.
  PROVIDERS = {
    'elevenlabs' => 'Crm::Ai::Voice::Elevenlabs',
    'openai' => 'Crm::Ai::Voice::Openai'
  }.freeze
  PROVIDER_IDS = PROVIDERS.keys.freeze
  # Services whose key is saved in Configurações da IA > Vozes.
  KEY_PROVIDERS = %w[elevenlabs].freeze
  MODES = %w[off when_audio always].freeze
  SPEEDS = (0.7..1.2)
  FEATURE = 'voice_reply'.freeze
  SAMPLE_FEATURE = 'voice_sample'.freeze
  # A longer answer goes as text: nobody listens to minutes of audio.
  MAX_CHARS = 1_500
  SAMPLE_CHARS = 200
  VOICE_ID_FORMAT = /\A[A-Za-z0-9_-]{1,120}\z/

  def self.provider_class(id)
    PROVIDERS[id.to_s]&.constantize
  end

  # Services the account can speak with now, in the order of the screen.
  def self.ready_providers(account)
    PROVIDER_IDS.select { |id| api_key(account, id).present? }
  end

  # The key of the account for this service, or nil. OpenAI with an address of
  # its own (a compatible service) has no voices.
  def self.api_key(account, provider)
    case provider.to_s
    when 'openai'
      key = CrmAiProviderKey.for(account, 'openai')
      key.api_key if key && key.api_base_url.blank?
    when *KEY_PROVIDERS
      CrmAiVoiceKey.usable.find_by(account_id: account.id, provider: provider.to_s)&.api_key
    end
  end

  # The service with the key of the account, or nil.
  def self.client(account, provider)
    key = api_key(account, provider)
    provider_class(provider)&.new(key) if key.present?
  end

  # The voice an agent uses when it chose none.
  def self.default_voice(provider)
    provider_class(provider)&.default_voice
  end

  # The audio type by its first bytes: Ogg (a voice message on WhatsApp) or MP3. nil for anything else.
  def self.content_type_of(audio)
    bytes = audio.to_s.b
    return 'audio/ogg' if bytes.start_with?('OggS'.b)
    return 'audio/mpeg' if bytes.start_with?('ID3'.b) || (bytes.getbyte(0) == 0xFF && bytes.getbyte(1).to_i.allbits?(0xE0))

    nil
  end
end
