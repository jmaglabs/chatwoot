# Respostas em áudio of the AI agents (Agente de IA > Configuração > Respostas em áudio).
#
# An agent may answer with a voice message when the customer sent an audio
# ('when_audio') or always ('always'), with a voice of a service the account
# has a key of (CrmAiVoiceKey, Integrações > Voz): ElevenLabs, Inworld,
# Deepgram or the ElevenLabs voices of OpenRouter. The text stays in the conversation for the team
# (Crm::AiAgents::VoiceReply).
#
# A new service: one class in voice/ with #speak, #voices and #test_connection
# that answers Opus in Ogg (a WhatsApp voice message), one line in PROVIDERS,
# its price in Crm::Ai::Pricing::VOICE and its name on the screen.
module Crm::Ai::Voice
  # Order of the screen.
  PROVIDERS = {
    'elevenlabs' => 'Crm::Ai::Voice::Elevenlabs',
    'inworld' => 'Crm::Ai::Voice::Inworld',
    'deepgram' => 'Crm::Ai::Voice::Deepgram',
    'openrouter' => 'Crm::Ai::Voice::Openrouter'
  }.freeze
  PROVIDER_IDS = PROVIDERS.keys.freeze
  # Every service keeps its key in Configurações da IA > Vozes.
  KEY_PROVIDERS = PROVIDER_IDS
  # Services that left the list (OpenAI, 21/12/2026: its voices shut down on
  # 06/01/2027). An agent that still has one answers in text (CrmAiAgentVoice).
  REMOVED_PROVIDERS = %w[openai].freeze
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

  # The key of the account for this service, or nil.
  def self.api_key(account, provider)
    key_in_use(account, provider)&.api_key
  end

  # Its CrmAiVoiceKey, or nil.
  def self.key_in_use(account, provider)
    return unless KEY_PROVIDERS.include?(provider.to_s)
    return Crm::Ai::AccountProvider.key_for(account, provider.to_s) if provider.to_s == Crm::Ai::AccountProvider::OPENROUTER

    CrmAiVoiceKey.usable.find_by(account_id: account.id, provider: provider.to_s)
  end

  # USD per 1.000 characters read, as the screen shows it. A service with
  # several models (OpenRouter) gives its cheapest one here and the dearest in
  # .max_price_per_thousand.
  def self.price_per_thousand(provider)
    prices_per_thousand(provider).min
  end

  def self.max_price_per_thousand(provider)
    prices_per_thousand(provider).max
  end

  def self.prices_per_thousand(provider)
    Array(provider_class(provider)&.models).filter_map { |model| price_per_thousand_of(model) }
  end

  def self.price_per_thousand_of(model)
    Crm::Ai::Pricing::VOICE[model.to_s]&.then { |per_million| (per_million.to_d / 1000).to_f }
  end

  # The model that reads with this voice, saved in the usage row and priced.
  def self.model_for(provider, voice_id)
    provider_class(provider)&.model_for(voice_id)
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
