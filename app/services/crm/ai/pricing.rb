# Estimated cost of CRM AI calls, in US dollar cents: the providers charge in dollars,
# so there is no exchange rate anywhere.
#
# Prices are USD per 1M tokens [input, output], from the providers' public price
# lists (same values as the RubyLLM registry, December 2026). A model id with a
# date suffix (e.g. "claude-haiku-4-5-20251001") uses its base entry.
#
# input_tokens is all the input. The part that went through the provider's prompt cache is
# charged apart (Crm::Ai::CachePricing).
#
# Unknown model: priced as UNKNOWN_MODEL_PRICE, the most expensive common tier,
# so an estimate errs on the side of spending less than the budget.
# There is no instance-wide AI setting: prices come only from this table, and for
# OpenRouter ("maker/model") from its public list of models (Crm::Ai::OpenrouterCatalog).
module Crm::Ai::Pricing
  # Marks the rows saved in dollars (crm_ai_usages, crm_ai_runs and crm_ai_settings).
  CURRENCY = 'USD'.freeze
  MODELS = {
    'openai' => {
      'gpt-6-luna' => [0.10, 0.50], 'gpt-6.1-terra' => [1.00, 5.00], 'gpt-6-sol' => [2.00, 10.00],
      'gpt-6.1-sol' => [2.00, 10.00], 'gpt-6-astra' => [10.00, 50.00], 'gpt-5.6-luna' => [0.20, 1.20],
      'gpt-5.6-terra' => [2.00, 12.00], 'gpt-5.6-sol' => [5.00, 30.00], 'gpt-5.5' => [5.00, 30.00],
      'gpt-5.4' => [2.50, 15.00], 'gpt-5.4-mini' => [0.75, 4.50], 'gpt-5.2' => [1.75, 14.00],
      'gpt-5.1' => [1.25, 10.00], 'gpt-5' => [1.25, 10.00], 'gpt-5-mini' => [0.25, 2.00],
      'gpt-4.1' => [2.00, 8.00], 'gpt-4.1-mini' => [0.40, 1.60], 'gpt-4o' => [2.50, 10.00], 'gpt-4o-mini' => [0.15, 0.60]
    },
    'anthropic' => {
      'claude-fable-5-1' => [10.00, 50.00], 'claude-fable-5' => [10.00, 50.00], 'claude-opus-5-5' => [4.00, 20.00],
      'claude-opus-5' => [5.00, 25.00], 'claude-opus-4-8' => [5.00, 25.00], 'claude-opus-4-5' => [5.00, 25.00],
      'claude-sonnet-5-5' => [2.00, 10.00], 'claude-sonnet-5' => [2.00, 10.00], 'claude-sonnet-4-6' => [3.00, 15.00],
      'claude-sonnet-4-5' => [3.00, 15.00], 'claude-haiku-4-5' => [1.00, 5.00]
    },
    'gemini' => {
      'gemini-3.8-flash' => [0.75, 3.75], 'gemini-3.7-flash' => [0.75, 3.75], 'gemini-3.6-flash' => [0.75, 3.75],
      'gemini-3.5-flash' => [1.50, 9.00], 'gemini-3.5-flash-lite' => [0.30, 2.50], 'gemini-3.1-flash-lite' => [0.25, 1.50],
      'gemini-2.5-pro' => [0.75, 3.75], 'gemini-2.5-flash' => [0.30, 2.50], 'gemini-2.5-flash-lite' => [0.10, 0.40]
    }
  }.freeze
  # Prices a provider has already announced: each one replaces the price above from its moment on.
  # Google (https://aistudio.google.com/docs/pricing, read on 27/12/2026) doubles 3.8 Flash and 3.6 Flash
  # "starting January 1, 2027". 2.5 Pro is billed at the 3.8 Flash rates since 01/12/2026, and the calls to
  # 3.7 Flash go to 3.8 Flash (its price was introductory "through December 31, 2026"). The day starts in
  # UTC, a few hours before Google's: an estimate errs on the side of spending less.
  ANNOUNCED = {
    Time.utc(2027, 1, 1) => %w[gemini-3.8-flash gemini-3.7-flash gemini-3.6-flash gemini-2.5-pro].index_with([1.50, 7.50])
  }.freeze
  # Models that charge the audio they receive apart from the text: USD per 1M input tokens.
  AUDIO_INPUT = { 'gemini-2.5-flash' => 1.00, 'gemini-2.5-flash-lite' => 0.30, 'gemini-3.1-flash-lite' => 0.50 }.freeze
  # Models that charge a transcription by the length of the audio: USD per minute.
  # openai/gpt-transcribe through OpenRouter: 0.000075 per second in its models API (23/12/2026).
  AUDIO_PER_MINUTE = { 'gpt-transcribe' => 0.0045, 'openai/gpt-transcribe' => 0.0045 }.freeze
  # Voices (Respostas em áudio): USD per 1M characters of text, by the pay-as-you-go
  # list of each service (12/2026): ElevenLabs, Inworld On-Demand and Deepgram Flux TTS.
  # The ElevenLabs models of OpenRouter by its models API (pricing.prompt per character, 23/12/2026).
  # gpt-4o-mini-tts stays for the usage rows from before OpenAI left the voices.
  VOICE = {
    'eleven_multilingual_v2' => 80.00, 'inworld-tts-2' => 20.00, 'flux-tts' => 45.00, 'gpt-4o-mini-tts' => 15.00,
    'elevenlabs/eleven-v4-turbo' => 40.00, 'elevenlabs/eleven-v4' => 80.00, 'elevenlabs/eleven-v3-conversational' => 40.00,
    'elevenlabs/eleven-v3' => 80.00, 'elevenlabs/eleven-flash-v2.5' => 40.00, 'elevenlabs/eleven-turbo-v2.5' => 40.00,
    'elevenlabs/eleven-multilingual-v2' => 80.00
  }.freeze
  UNKNOWN_VOICE_PRICE = 80.00
  UNKNOWN_MODEL_PRICE = [10.00, 50.00].freeze
  TOKENS_PER_UNIT = 1_000_000

  class << self
    # Known model ids of a provider (OpenRouter: its list, newest first).
    def models_for(provider)
      return Crm::Ai::OpenrouterCatalog.ids if provider.to_s == Crm::Ai::AccountProvider::OPENROUTER

      MODELS.fetch(provider.to_s, {}).keys
    end

    # [input, output] USD per 1M tokens.
    def price_for(model)
      name = model.to_s
      table_price(name) || openrouter_price(name) || UNKNOWN_MODEL_PRICE
    end

    def known?(model)
      name = model.to_s
      (table_price(name) || openrouter_price(name)).present?
    end

    # Provider that offers this model, or nil when the model is not in the list.
    # Every "maker/model" is OpenRouter's.
    def provider_of(model)
      return Crm::Ai::AccountProvider::OPENROUTER if openrouter_id?(model.to_s)

      base = base_name(model.to_s)
      MODELS.find { |_provider, models| models.key?(base) }&.first
    end

    # Cost in US dollar cents, 6 decimals. cache_read_tokens and cache_write_tokens are the
    # parts of input_tokens that were read from and written to the prompt cache.
    def cost_cents(model:, input_tokens:, output_tokens:, cache_read_tokens: 0, cache_write_tokens: 0)
      input_price, output_price = price_for(model)
      input = Crm::Ai::CachePricing.input_units(base_name(model.to_s), input_price.to_d, total: input_tokens.to_i, read: cache_read_tokens.to_i,
                                                                                         write: cache_write_tokens.to_i)
      ((input + (output_tokens.to_i * output_price.to_d)) / TOKENS_PER_UNIT * 100).round(6)
    end

    # The most a call of this size costs, before it is made: all of the input is written to
    # the cache of a model that charges for it.
    def estimate_cents(model:, input_tokens:, output_tokens:)
      writes = Crm::Ai::CachePricing.writes?(base_name(model.to_s.delete_prefix('openai/')))
      cost_cents(model: model, input_tokens: input_tokens, output_tokens: output_tokens, cache_write_tokens: writes ? input_tokens : 0)
    end

    # Cost of turning an audio into text, in US dollar cents.
    def audio_cost_cents(model:, seconds:, input_tokens:, output_tokens:)
      per_minute = AUDIO_PER_MINUTE[model.to_s]
      return (seconds.to_d / 60 * per_minute.to_d * 100).round(6) if per_minute

      input_price, output_price = price_for(model)
      input_price = AUDIO_INPUT.fetch(base_name(model.to_s), input_price)
      usd = ((input_tokens.to_i * input_price.to_d) + (output_tokens.to_i * output_price.to_d)) / TOKENS_PER_UNIT
      (usd * 100).round(6)
    end

    # Cost of reading a text aloud, in US dollar cents.
    def voice_cost_cents(model:, characters:)
      per_million = VOICE.fetch(model.to_s, UNKNOWN_VOICE_PRICE)
      (characters.to_i * per_million.to_d / TOKENS_PER_UNIT * 100).round(6)
    end

    # What a list of announced prices says of a model now, or nil.
    def announced(list, model)
      list.select { |from, _prices| Time.current >= from }.values.reduce({}, :merge)[model]
    end

    private

    def openrouter_id?(name)
      name.include?('/') && name.match?(Crm::Ai::AccountProvider::OPENROUTER_MODEL_FORMAT)
    end

    def openrouter_price(name)
      return unless openrouter_id?(name)

      Crm::Ai::OpenrouterCatalog.find(name)&.then { |model| [model.input_price, model.output_price] }
    end

    def table_price(name)
      base = base_name(name)
      announced(ANNOUNCED, base) || MODELS.values.reduce(:merge)[base]
    end

    def base_name(name)
      keys = MODELS.values.flat_map(&:keys)
      return name if keys.include?(name)

      keys.select { |key| name.start_with?("#{key}-") && name.delete_prefix("#{key}-").match?(/\A\d{6,8}\z/) }.max_by(&:length)
    end
  end
end
