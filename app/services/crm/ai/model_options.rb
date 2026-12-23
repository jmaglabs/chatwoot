# What one model accepts in a call: protocol, reasoning effort, temperature, output limit, photos and audios.
#
# OpenAI models that reason refuse a call (400) that has a temperature while
# reasoning is on, and most of them reason when no effort is sent. The newest ones
# also refuse tools outside the Responses API. So, on api.openai.com, these models
# use that API with the lowest effort they accept ("none" when there is one):
# https://developers.openai.com/api/docs/guides/reasoning
#
# An address of the account's own may not have the Responses API nor the effort
# option, so those calls keep Chat Completions and only leave the temperature out.
#
# Gemini models that think get the same room in the output limit (see gemini_thinking?).
#
# OpenRouter models come from its list (Crm::Ai::OpenrouterCatalog): a model that
# lets reasoning be chosen gets the lowest effort it accepts, in the reasoning
# object of OpenRouter, and room for it when it still reasons; the temperature only
# goes to a model that lists it. https://openrouter.ai/docs/guides/best-practices/reasoning-tokens
class Crm::Ai::ModelOptions
  # Lowest first; "high" and above are never our choice, only the model's.
  EFFORTS = %w[none minimal low medium].freeze
  # Reasoning counts in the output limit: without room for it the answer comes back empty.
  REASONING_TOKENS = 4_000
  # Smallest max_output_tokens the Responses API accepts.
  MIN_OUTPUT_TOKENS = 16

  # OpenRouter hears every audio with its transcription model (Crm::Ai::Transcriber).
  def self.takes_audio?(provider)
    provider != 'anthropic'
  end

  # Model ids of a provider that are known to refuse photos ('image') or audios ('audio'), for the screens.
  # OpenRouter's come with its list of models (Crm::Ai::OpenrouterCatalog).
  def self.models_without(kind, provider)
    return [] if kind == 'audio' && provider != 'gemini'
    return [] if provider == Crm::Ai::AccountProvider::OPENROUTER

    Llm::Config.initialize!
    RubyLLM.models.by_provider(provider).chat_models.reject { |model| model.modalities.input.include?(kind) }.map(&:id).sort
  end

  def initialize(provider:, model:, standard_openai:)
    @provider = provider
    @model = model
    @standard_openai = standard_openai
  end

  def apply_to(llm)
    return llm.with_provider_options(reasoning: { effort: openrouter_effort }) if openrouter_effort

    llm.with_thinking(effort: effort.to_sym) if effort
    llm
  end

  def protocol
    :responses if reasoning_call?
  end

  # nil when the model decides.
  def effort
    (EFFORTS & efforts).first if reasoning_call?
  end

  def temperature(value)
    return if value.nil?
    return openrouter_temperature(value) if openrouter?
    return if openai? && (efforts.any? ? effort != 'none' : unknown_standard_model?)

    Llm::Models.temperature_for(@model, value)
  rescue RubyLLM::ModelNotFoundError
    value
  end

  def output_limit(tokens)
    return tokens + REASONING_TOKENS if gemini_thinking? || openrouter_reasoning?
    return tokens unless reasoning_call?

    [tokens + reasoning_tokens, MIN_OUTPUT_TOKENS].max
  end

  # Extra output of a model that cannot turn reasoning off.
  def reasoning_tokens
    return REASONING_TOKENS if gemini_thinking? || openrouter_reasoning?

    reasoning_call? && effort != 'none' ? REASONING_TOKENS : 0
  end

  # true, false, or nil when the model is not in the list: then only the call tells.
  def sees_images?
    return listed&.images if openrouter?

    takes?('image')
  end

  # OpenAI and OpenRouter turn audio into text with a model of their own (Crm::Ai::Transcriber), whatever
  # the model of the agent is; Anthropic takes no audio at all.
  def hears_audio?
    case @provider
    when 'openai', Crm::Ai::AccountProvider::OPENROUTER then true
    when 'gemini' then takes?('audio')
    else false
    end
  end

  private

  def takes?(kind)
    registered&.modalities&.input&.include?(kind)
  end

  def openai?
    @provider == 'openai'
  end

  def openrouter?
    @provider == Crm::Ai::AccountProvider::OPENROUTER
  end

  # Only to a model that lists it; without the list, the model's own.
  def openrouter_temperature(value)
    value if listed&.temperature
  end

  # The lowest effort the OpenRouter model accepts; nil when it takes none.
  def openrouter_effort
    return unless openrouter?

    efforts = Array(listed&.efforts)
    efforts -= ['none'] if listed&.mandatory
    (EFFORTS & efforts).first
  end

  # A model that may reason and was not told to stop. Not in the list: room too.
  def openrouter_reasoning?
    openrouter? && (listed.nil? || listed.reasoning) && openrouter_effort != 'none'
  end

  def listed
    return @listed if defined?(@listed)

    @listed = Crm::Ai::OpenrouterCatalog.find(@model)
  end

  # Gemini thinks before answering and the thinking counts in maxOutputTokens: with a low limit
  # (a classification of 20 tokens) all of it goes to thinking and the answer comes back empty.
  # A model that is not in the list gets the room too; only one known not to think goes without.
  def gemini_thinking?
    @provider == 'gemini' && registered&.supports?(:reasoning) != false
  end

  def reasoning_call?
    @standard_openai && efforts.any?
  end

  def unknown_standard_model?
    @standard_openai && registered.nil?
  end

  def efforts
    @efforts ||= openai? ? Array(registered&.reasoning_option_values(:effort)) : []
  end

  def registered
    return @registered if defined?(@registered)

    Llm::Config.initialize!
    @registered = begin
      RubyLLM.models.find(@model, provider: @provider)
    rescue RubyLLM::ModelNotFoundError
      nil
    end
  end
end
