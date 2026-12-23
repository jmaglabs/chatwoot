# The AI provider of one call: the provider and model chosen for an AI agent, or
# for AI without an agent ("Funções sem agente" in Configurações > Inteligência
# artificial), with the account's own key of that provider and its optional API
# address (CrmAiProviderKey). OpenRouter has one key for everything, saved where it
# was first saved (CrmAiVoiceKey, Integrações > OpenRouter): chat, photos, audios and
# voices; its switch turns all of it on or off. There is no default provider, no platform (Super
# Admin) key and no environment fallback: without a choice or without its key, AI
# makes no calls, and never moves to another provider. The key never leaves this class.
class Crm::Ai::AccountProvider
  PROVIDERS = %w[openai anthropic gemini openrouter].freeze
  # Providers whose key is a CrmAiProviderKey; OpenRouter's is a CrmAiVoiceKey.
  KEY_PROVIDERS = %w[openai anthropic gemini].freeze
  OPENROUTER = 'openrouter'.freeze
  # The provider of a blank crm_ai_settings.provider, from before CrmAiProviderKey.
  DEFAULT_PROVIDER = 'openai'.freeze
  MODEL_FORMAT = /\A[a-zA-Z0-9][a-zA-Z0-9._:-]{0,119}\z/
  # An OpenRouter model is "maker/model", e.g. "openai/gpt-6-luna" or "~anthropic/claude-haiku-latest".
  OPENROUTER_MODEL_FORMAT = %r{\A~?[a-z0-9][a-z0-9._-]{0,39}/[a-zA-Z0-9][a-zA-Z0-9._:-]{0,77}\z}
  # The model suggested on the screens and used to test a key (OpenAI: the app default in config/llm.yml).
  DEFAULT_MODELS = { 'anthropic' => 'claude-haiku-4-5', 'gemini' => 'gemini-3.5-flash-lite', 'openrouter' => 'openai/gpt-6-luna' }.freeze
  CONNECTION_TEST_PROMPT = 'Reply with OK.'.freeze
  CONNECTION_TEST_TOKENS = 16
  # The OpenRouter key test (Crm::Ai::Voice::Provider codes) in the codes of Crm::Ai::Errors.
  OPENROUTER_TEST_CODES = { 'invalid_key' => 'unauthorized', 'no_credits' => 'payment_required', 'rate_limited' => 'rate_limited',
                            'timeout' => 'timeout' }.freeze

  # Raised before a call when the saved API address now points to an internal network.
  class EndpointBlocked < RubyLLM::ConfigurationError; end

  class << self
    def for_agent(agent)
      new(agent.account, provider: agent.provider, model: agent.model)
    end

    # AI agents never use this choice.
    def without_agent(account, settings: CrmAiSetting.for(account))
      new(account, provider: settings.agentless_provider, model: settings.agentless_model)
    end

    # The agent given, else the one that answers in the conversation, else the choice for AI
    # without an agent. An agent whose key is missing stays blocked.
    def resolve(account, agent: nil, conversation: nil, settings: nil)
      agent ||= CrmAiAgent.for_conversation(conversation) if conversation
      agent ? for_agent(agent) : without_agent(account, settings: settings || CrmAiSetting.for(account))
    end

    # Whether any AI of the account can run: an agent or AI without an agent has its key.
    def any_ready?(account, settings: CrmAiSetting.for(account))
      providers = ready_providers(account)
      return false if providers.empty?
      return true if settings.agentless_model.present? && providers.include?(settings.agentless_provider)

      CrmAiAgent.where(account_id: account.id, provider: providers).where.not(model: nil).exists?
    end

    # Providers the account has a key of (OpenRouter: a key that is turned on).
    def ready_providers(account)
      providers = CrmAiProviderKey.where(account_id: account.id, provider: KEY_PROVIDERS).pluck(:provider)
      providers << OPENROUTER if CrmAiVoiceKey.usable.exists?(account_id: account.id, provider: OPENROUTER)
      providers
    end

    # The saved key of a provider (api_key and api_base_url), or nil. OpenRouter's only while it is turned on.
    def key_for(account, provider)
      return CrmAiVoiceKey.usable.find_by(account_id: account.id, provider: OPENROUTER) if provider == OPENROUTER

      CrmAiProviderKey.for(account, provider) if KEY_PROVIDERS.include?(provider)
    end

    def valid_model?(provider, model)
      model.to_s.match?(provider == OPENROUTER ? OPENROUTER_MODEL_FORMAT : MODEL_FORMAT)
    end

    # A model id of any provider, before the provider is known.
    def model_format?(model)
      model.to_s.match?(MODEL_FORMAT) || model.to_s.match?(OPENROUTER_MODEL_FORMAT)
    end

    def default_model_for(slug)
      return Llm::Models.default_model_for('conversation_completion') if slug == 'openai'

      DEFAULT_MODELS[slug]
    end
  end

  attr_reader :model

  def initialize(account, provider:, model:)
    @account = account
    @chosen_provider = provider
    @model = model.presence
  end

  def provider
    @chosen_provider if PROVIDERS.include?(@chosen_provider)
  end

  # True when a provider and a model were chosen and the account has that provider's key.
  # Never exposes the key.
  def configured?
    provider.present? && model.present? && key.present?
  end

  # True when calls go to api.openai.com (OpenAI without a custom address).
  def standard_openai?
    provider == 'openai' && key&.api_base_url.blank?
  end

  def chat
    with_context do |context|
      llm = context.chat(model: model, provider: provider.to_sym, assume_model_exists: true, **{ protocol: options.protocol }.compact)
      options.apply_to(llm)
    end
  end

  # What the chosen model accepts in a call.
  def options
    @options ||= Crm::Ai::ModelOptions.new(provider: provider, model: model, standard_openai: standard_openai?)
  end

  # Yields a RubyLLM context set up with the account key, or returns nil when
  # the account has no key. The key stays inside the context.
  def with_context
    return unless configured?

    check_endpoint!
    Llm::Config.initialize!
    yield RubyLLM.context { |config| configure(config) }
  end

  # Smallest possible call with the saved key. Returns nil when it worked, or the
  # error code (Crm::Ai::Errors) when it did not. Not recorded as usage. OpenRouter
  # reads the key itself, which costs nothing.
  def test_connection
    return openrouter_test if provider == OPENROUTER

    llm = chat
    return 'provider_missing' if llm.nil?

    llm.with_max_output_tokens(options.output_limit(CONNECTION_TEST_TOKENS))
    llm.ask(CONNECTION_TEST_PROMPT)
    nil
  rescue *Crm::Ai::Errors::PROVIDER => e
    Rails.logger.warn("CRM AI connection test failed for account #{@account.id}: #{Crm::Ai::Errors.log_detail(e)}")
    e.is_a?(EndpointBlocked) ? 'endpoint_blocked' : Crm::Ai::Errors.code_for(e)
  end

  private

  def openrouter_test
    return 'provider_missing' unless configured?

    code = Crm::Ai::Voice::Openrouter.new(key.api_key).test_connection
    code && OPENROUTER_TEST_CODES.fetch(code, 'provider_unavailable')
  end

  def key
    return @key if defined?(@key)

    @key = provider && self.class.key_for(@account, provider)
  end

  def configure(config)
    config.public_send("#{provider}_api_key=", key.api_key)
    # Always set the address: the global RubyLLM config may hold the Captain one.
    config.public_send("#{provider}_api_base=", key.api_base_url.presence)
    return unless provider == 'openai'

    config.openai_organization_id = nil
    config.openai_project_id = nil
  end

  # The URL was checked on save; the DNS answer is checked again here, before
  # every call, so a host cannot be pointed at the server's own network later.
  def check_endpoint!
    url = key.api_base_url.presence
    return if url.nil?

    raise EndpointBlocked, 'endpoint not allowed' if Integrations::ExternalContactLookup::EndpointPolicy.violation(url)

    host = URI.parse(url).hostname
    addresses = Resolv.getaddresses(host)
    raise EndpointBlocked, 'endpoint not resolved' if addresses.empty?
    raise EndpointBlocked, 'endpoint not allowed' if addresses.any? { |ip| SsrfFilter.send(:unsafe_ip_address?, IPAddr.new(ip)) }
  end
end
