class SupportTriage::Provider
  PROVIDERS = {
    'openai' => %w[CAPTAIN_OPEN_AI_API_KEY CAPTAIN_OPEN_AI_MODEL],
    'anthropic' => %w[CRM_TRIAGE_ANTHROPIC_API_KEY CRM_TRIAGE_ANTHROPIC_MODEL],
    'gemini' => %w[CRM_TRIAGE_GEMINI_API_KEY CRM_TRIAGE_GEMINI_MODEL]
  }.freeze
  SELECTOR = 'CRM_TRIAGE_PROVIDER'.freeze
  SETTINGS = [SELECTOR, *PROVIDERS.values.flatten].freeze
  MODEL_FORMAT = /\A[a-zA-Z0-9][a-zA-Z0-9._:-]{0,119}\z/

  def initialize(account)
    @account = account
    @settings = InstallationConfig.where(name: SETTINGS).index_by(&:name).transform_values(&:value)
  end

  def chat
    provider = @settings[SELECTOR].presence || 'openai'
    return unless PROVIDERS.key?(provider)

    key_name, model_name = PROVIDERS.fetch(provider)
    api_key = @settings[key_name].presence
    model = @settings[model_name].presence
    return openai_chat(api_key, model) if provider == 'openai'
    return if api_key.blank? || model.blank?

    Llm::Config.initialize!
    context = RubyLLM.context { |config| config.public_send("#{provider}_api_key=", api_key) }
    context.chat(model: model, provider: provider.to_sym, assume_model_exists: true)
  end

  private

  def openai_chat(api_key, model)
    api_key ||= ENV['CRM_TRIAGE_PILOT_OPENAI_API_KEY'].presence
    return if api_key.blank?

    Llm::Config.with_api_key(api_key) do |context|
      if model
        context.chat(model: model, provider: :openai, assume_model_exists: true)
      else
        route = Llm::FeatureRouter.resolve(feature: 'conversation_completion', account: @account)
        context.chat(model: route.fetch(:model))
      end
    end
  end
end
