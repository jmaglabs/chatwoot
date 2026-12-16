# Resolves the AI provider, key and model registered in Super Admin and builds a
# RubyLLM chat for it. Keys only live in InstallationConfig and never leave this
# class. `provider:`/`model:` let an account pick another registered provider or
# model (CRM AI settings); blank values keep the Super Admin choice.
class SupportTriage::Provider
  PROVIDERS = {
    'openai' => %w[CAPTAIN_OPEN_AI_API_KEY CAPTAIN_OPEN_AI_MODEL],
    'anthropic' => %w[CRM_TRIAGE_ANTHROPIC_API_KEY CRM_TRIAGE_ANTHROPIC_MODEL],
    'gemini' => %w[CRM_TRIAGE_GEMINI_API_KEY CRM_TRIAGE_GEMINI_MODEL]
  }.freeze
  SELECTOR = 'CRM_TRIAGE_PROVIDER'.freeze
  SETTINGS = [SELECTOR, *PROVIDERS.values.flatten].freeze
  MODEL_FORMAT = /\A[a-zA-Z0-9][a-zA-Z0-9._:-]{0,119}\z/
  OPENAI_FALLBACK_KEY_ENV = 'CRM_TRIAGE_PILOT_OPENAI_API_KEY'.freeze

  def initialize(account, provider: nil, model: nil)
    @account = account
    @provider_override = provider.presence
    @model_override = model.presence
    @settings = InstallationConfig.where(name: SETTINGS).index_by(&:name).transform_values(&:value)
  end

  # Provider chosen in Super Admin ('openai' when unset).
  def default_provider
    @settings[SELECTOR].presence || 'openai'
  end

  # Provider used for requests, or nil when the selected value is unknown.
  def provider
    slug = @provider_override || default_provider
    slug if PROVIDERS.key?(slug)
  end

  # Model used for requests, or nil when none can be resolved.
  def model
    return if provider.nil?

    @model ||= explicit_model || default_openai_model
  end

  # True when the selected provider has a key and a model. Never exposes the key.
  def configured?
    provider.present? && key_registered?(provider) && model.present?
  end

  # True when Super Admin holds a key for `slug`.
  def key_registered?(slug)
    PROVIDERS.key?(slug) && api_key_for(slug).present?
  end

  def chat
    return unless configured?
    return openai_chat if provider == 'openai'

    Llm::Config.initialize!
    context = RubyLLM.context { |config| config.public_send("#{provider}_api_key=", api_key_for(provider)) }
    context.chat(model: model, provider: provider.to_sym, assume_model_exists: true)
  end

  private

  def api_key_for(slug)
    key = @settings[PROVIDERS.fetch(slug).first].presence
    key ||= ENV.fetch(OPENAI_FALLBACK_KEY_ENV, nil).presence if slug == 'openai'
    key
  end

  def explicit_model
    @model_override || @settings[PROVIDERS.fetch(provider).last].presence
  end

  def default_openai_model
    return unless provider == 'openai'

    Llm::FeatureRouter.resolve(feature: 'conversation_completion', account: @account).fetch(:model)
  end

  def openai_chat
    Llm::Config.with_api_key(api_key_for('openai')) do |context|
      if explicit_model
        context.chat(model: explicit_model, provider: :openai, assume_model_exists: true)
      else
        context.chat(model: model)
      end
    end
  end
end
