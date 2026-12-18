# AI provider of one account: the provider, API key and optional API address
# the account administrator saved in Configurações > Inteligência artificial,
# with the model of the AI agent that is answering. AI without an agent (reply
# suggestions, follow-ups, self-learning...) uses the provider's default model.
# There is no platform (Super Admin) key and no environment fallback: without
# the account key, AI makes no calls. The key never leaves this class.
class Crm::Ai::AccountProvider
  PROVIDERS = %w[openai anthropic gemini].freeze
  DEFAULT_PROVIDER = 'openai'.freeze
  MODEL_FORMAT = /\A[a-zA-Z0-9][a-zA-Z0-9._:-]{0,119}\z/
  # Used when the AI agent has no model (OpenAI: the app default in config/llm.yml).
  DEFAULT_MODELS = { 'anthropic' => 'claude-haiku-4-5', 'gemini' => 'gemini-3.5-flash-lite' }.freeze
  CONNECTION_TEST_PROMPT = 'Reply with OK.'.freeze

  # Raised before a call when the saved API address now points to an internal network.
  class EndpointBlocked < RubyLLM::ConfigurationError; end

  attr_reader :settings

  # model: the model of the AI agent; nil for AI without an agent.
  def initialize(settings, model: nil)
    @settings = settings
    @agent_model = model.presence
  end

  def provider
    slug = settings.provider.presence || DEFAULT_PROVIDER
    slug if PROVIDERS.include?(slug)
  end

  def model
    return if provider.nil?

    @agent_model || address_model || default_model_for(provider)
  end

  def default_model_for(slug)
    return Llm::Models.default_model_for('conversation_completion') if slug == 'openai'

    DEFAULT_MODELS[slug]
  end

  # True when the account saved a key for its provider. Never exposes the key.
  def configured?
    provider.present? && settings.api_key.present? && model.present?
  end

  # True when calls go to api.openai.com (OpenAI without a custom address).
  def standard_openai?
    provider == 'openai' && settings.api_base_url.blank?
  end

  # Only an account with its own API address (proxy or compatible service) sets a
  # model here, because the provider's default may not exist there. At the official
  # address a model saved before each agent had its own is ignored.
  def address_model
    settings.model.presence if settings.api_base_url.present?
  end

  def chat
    with_context { |context| context.chat(model: model, provider: provider.to_sym, assume_model_exists: true) }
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

    llm.with_max_output_tokens(16)
    llm.ask(CONNECTION_TEST_PROMPT)
    nil
  rescue *Crm::Ai::Errors::PROVIDER => e
    Rails.logger.warn("CRM AI connection test failed for account #{settings.account_id}: #{e.class}")
    e.is_a?(EndpointBlocked) ? 'endpoint_blocked' : Crm::Ai::Errors.code_for(e)
  end

  private

  def configure(config)
    config.public_send("#{provider}_api_key=", settings.api_key)
    # Always set the address: the global RubyLLM config may hold the Captain one.
    config.public_send("#{provider}_api_base=", settings.api_base_url.presence)
    return unless provider == 'openai'

    config.openai_organization_id = nil
    config.openai_project_id = nil
  end

  # The URL was checked on save; the DNS answer is checked again here, before
  # every call, so a host cannot be pointed at the server's own network later.
  def check_endpoint!
    url = settings.api_base_url.presence
    return if url.nil?

    raise EndpointBlocked, 'endpoint not allowed' if Integrations::ExternalContactLookup::EndpointPolicy.violation(url)

    host = URI.parse(url).hostname
    addresses = Resolv.getaddresses(host)
    raise EndpointBlocked, 'endpoint not resolved' if addresses.empty?
    raise EndpointBlocked, 'endpoint not allowed' if addresses.any? { |ip| SsrfFilter.send(:unsafe_ip_address?, IPAddr.new(ip)) }
  end
end
