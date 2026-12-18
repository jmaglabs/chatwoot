# The AI provider of one call: the provider and model chosen for an AI agent, or
# for AI without an agent ("Funções sem agente" in Configurações > Inteligência
# artificial), with the account's own key of that provider and its optional API
# address (CrmAiProviderKey). There is no default provider, no platform (Super
# Admin) key and no environment fallback: without a choice or without its key, AI
# makes no calls, and never moves to another provider. The key never leaves this class.
class Crm::Ai::AccountProvider
  PROVIDERS = %w[openai anthropic gemini].freeze
  # The provider of a blank crm_ai_settings.provider, from before CrmAiProviderKey.
  DEFAULT_PROVIDER = 'openai'.freeze
  MODEL_FORMAT = /\A[a-zA-Z0-9][a-zA-Z0-9._:-]{0,119}\z/
  # The model suggested on the screens and used to test a key (OpenAI: the app default in config/llm.yml).
  DEFAULT_MODELS = { 'anthropic' => 'claude-haiku-4-5', 'gemini' => 'gemini-3.5-flash-lite' }.freeze
  CONNECTION_TEST_PROMPT = 'Reply with OK.'.freeze
  CONNECTION_TEST_TOKENS = 16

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

    # Providers the account has a key of.
    def ready_providers(account)
      CrmAiProviderKey.where(account_id: account.id, provider: PROVIDERS).pluck(:provider)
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
  # error code (Crm::Ai::Errors) when it did not. Not recorded as usage.
  def test_connection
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

  def key
    return @key if defined?(@key)

    @key = provider && CrmAiProviderKey.for(@account, provider)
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
