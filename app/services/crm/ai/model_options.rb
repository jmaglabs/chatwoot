# What one model accepts in a call: protocol, reasoning effort, temperature and output limit.
#
# OpenAI models that reason refuse a call (400) that has a temperature while
# reasoning is on, and most of them reason when no effort is sent. The newest ones
# also refuse tools outside the Responses API. So, on api.openai.com, these models
# use that API with the lowest effort they accept ("none" when there is one):
# https://developers.openai.com/api/docs/guides/reasoning
#
# An address of the account's own may not have the Responses API nor the effort
# option, so those calls keep Chat Completions and only leave the temperature out.
class Crm::Ai::ModelOptions
  # Lowest first; "high" and above are never our choice, only the model's.
  EFFORTS = %w[none minimal low medium].freeze
  # Reasoning counts in the output limit: without room for it the answer comes back empty.
  REASONING_TOKENS = 4_000
  # Smallest max_output_tokens the Responses API accepts.
  MIN_OUTPUT_TOKENS = 16

  def initialize(provider:, model:, standard_openai:)
    @provider = provider
    @model = model
    @standard_openai = standard_openai
  end

  def apply_to(llm)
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
    return if openai? && (efforts.any? ? effort != 'none' : unknown_standard_model?)

    Llm::Models.temperature_for(@model, value)
  rescue RubyLLM::ModelNotFoundError
    value
  end

  def output_limit(tokens)
    return tokens unless reasoning_call?

    [tokens + reasoning_tokens, MIN_OUTPUT_TOKENS].max
  end

  # Extra output of a model that cannot turn reasoning off.
  def reasoning_tokens
    reasoning_call? && effort != 'none' ? REASONING_TOKENS : 0
  end

  private

  def openai?
    @provider == 'openai'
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
