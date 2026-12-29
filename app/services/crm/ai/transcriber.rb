# Turns one audio into text with the key and the provider of an AI agent:
#
#   result = Crm::Ai::Transcriber.new(account: account, agent: agent, conversation: conversation).call(audio_file)
#   result.ok? ? result.content : (result.blocked_reason || result.error_code)
#
# The same checks and the same usage row of every AI call (Crm::Ai::Client). With
# OpenAI the transcription model does it, charged per minute; with OpenRouter, the
# same OpenAI model through it (POST /audio/transcriptions, no prompt:
# https://openrouter.ai/docs/guides/overview/multimodal/stt); with Gemini, the
# model of the agent. An audio without speech gives an empty text. A recording that no
# agent of ours answers (Crm::Ai::CallText) comes with source: and provider: instead. Raises
# Crm::Ai::MediaError when neither the provider nor a reserve of the account takes audio or this format.
class Crm::Ai::Transcriber < Crm::Ai::Client
  FEATURE = 'audio_transcription'.freeze
  OPENAI_MODEL = 'gpt-transcribe'.freeze
  OPENROUTER_MODEL = 'openai/gpt-transcribe'.freeze
  OPENAI_MODELS = { 'openai' => OPENAI_MODEL, 'openrouter' => OPENROUTER_MODEL }.freeze
  # A short audio is easily heard in another language. Only a hint, and only for accounts in one of these.
  LANGUAGES = %w[pt es en].freeze
  NO_SPEECH = '[no speech]'.freeze
  GEMINI_PROMPT = 'Write it in the language that is spoken, word by word, without translating, summarizing or adding anything. ' \
                  "When nobody speaks, respond only with #{NO_SPEECH}.".freeze
  # Formats of Crm::Ai::AudioFile that OpenAI refuses.
  OPENAI_REFUSES = %w[aac].freeze
  GEMINI_TOKENS_PER_SECOND = 32
  # Fast speech, for the estimate.
  OUTPUT_TOKENS_PER_SECOND = 6

  def initialize(account:, agent: nil, conversation: nil, feature: FEATURE, source: agent, provider: nil) # rubocop:disable Metrics/ParameterLists
    super
  end

  def call(audio)
    candidates = chain.candidates(provider) { |item| refusal(item, audio).nil? }
    problem = refusal(provider, audio)
    raise Crm::Ai::MediaError, problem if problem && candidates.empty?

    with_reserves(candidates) do
      @seconds = audio.seconds
      reason, reservation = reserve(estimated_cost(audio))
      next blocked(reason) if reason

      transcribe(audio, reservation)
    end
  end

  private

  # Why this AI does not take the audio, or nil.
  def refusal(item, audio)
    return 'audio_not_accepted' if item.configured? && item.options.hears_audio? == false

    'audio_format' if OPENAI_MODELS.key?(item.provider) && OPENAI_REFUSES.include?(audio.format)
  end

  def transcribe(audio, reservation)
    @seconds = 0
    with_failures(reservation) do |started|
      response = audio.with_path { |path| provider.with_context { |context| context.transcribe(path, **request) } }
      raise RubyLLM::ConfigurationError, 'provider unavailable' if response.nil?

      @seconds = response.duration.to_f.positive? ? response.duration : audio.seconds
      usage = record_usage('ok', response: response, latency_ms: elapsed_ms(started), reservation: reservation)
      Crm::Ai::Result.success(content: spoken(response.text), usage: usage)
    end
  end

  def request
    { model: model, provider: provider.provider.to_sym, assume_model_exists: true, **request_hint }
  end

  # OpenRouter takes one language or none: none, so it hears the language spoken.
  def request_hint
    return {} if openrouter?

    openai? ? language_hint : { prompt: GEMINI_PROMPT }
  end

  def language_hint
    LANGUAGES.include?(account.locale.to_s.first(2)) ? { provider_options: { languages: LANGUAGES } } : {}
  end

  def spoken(text)
    text = text.to_s.strip
    text.casecmp?(NO_SPEECH) ? '' : text
  end

  def openai?
    provider.provider == 'openai'
  end

  def openrouter?
    provider.provider == Crm::Ai::AccountProvider::OPENROUTER
  end

  def model
    OPENAI_MODELS.fetch(provider.provider, provider.model)
  end

  def usage_identity
    provider.configured? ? super.merge(model: model) : super
  end

  def estimated_cost(audio)
    return 0 unless settings.enabled? && provider.configured?

    cost_of(model, (audio.seconds * GEMINI_TOKENS_PER_SECOND).ceil, (audio.seconds * OUTPUT_TOKENS_PER_SECOND).ceil)
  end

  # @seconds: what is charged per minute. Zero while the provider has not answered: an error costs nothing.
  def cost_of(model, input_tokens, output_tokens, *_cached)
    Crm::Ai::Pricing.audio_cost_cents(model: model, seconds: @seconds, input_tokens: input_tokens, output_tokens: output_tokens)
  end
end
