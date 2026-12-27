# The AI provider of one call: the provider and model chosen for an AI agent or, for the
# Equipe de IA and AI without an agent, the main AI of the account (Configurações da IA >
# Geral), with the account's own key of that provider and its optional API
# address (CrmAiProviderKey). OpenRouter has one key for everything, saved where it
# was first saved (CrmAiVoiceKey, Integrações > OpenRouter): chat, photos, audios and
# voices; its switch turns all of it on or off. There is no default provider, no platform (Super
# Admin) key and no environment fallback: without a choice or without its key, AI
# makes no calls. Another AI only takes over when the account put it in its list (Crm::Ai::AccountChain).
# The key goes no further than the Crm::Ai classes.
#
# The provider chosen may be ACCOUNT ("IA principal da conta"): the first of that list.
class Crm::Ai::AccountProvider
  PROVIDERS = %w[openai anthropic gemini openrouter].freeze
  # Providers whose key is a CrmAiProviderKey; OpenRouter's is a CrmAiVoiceKey.
  KEY_PROVIDERS = %w[openai anthropic gemini].freeze
  OPENROUTER = 'openrouter'.freeze
  # Chosen instead of a provider: whatever is the main AI of the account, without a model of its own.
  ACCOUNT = 'account'.freeze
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
      choose(agent.account, agent.provider, agent.model)
    end

    # The Equipe de IA and AI without an agent (suggestions, summaries, labels, follow-ups, learning,
    # FAQ) have no choice of their own: always the main AI of the account, then its reserves.
    def without_agent(account, settings: nil)
      choose(account, ACCOUNT, nil, settings: settings)
    end

    # What answers for a choice: its own provider and model or, for ACCOUNT and for one whose key is
    # gone, the main AI of the account. No choice at all is AI turned off, so it stays without one.
    def choose(account, provider, model, settings: nil)
      own = new(account, provider: provider, model: model)
      return own if provider.blank? || own.configured?

      Crm::Ai::AccountChain.new(account, settings: settings).main || own
    end

    # The agent given, else the one that answers in the conversation, else the main AI of the account.
    def resolve(account, agent: nil, conversation: nil, settings: nil)
      agent ||= CrmAiAgent.for_conversation(conversation) if conversation
      agent ? for_agent(agent) : without_agent(account, settings: settings)
    end

    # Whether any AI of the account can run: it has a main AI, or an agent has its key.
    def any_ready?(account, settings: CrmAiSetting.for(account))
      Crm::Ai::Readiness.new(account, settings: settings).any?
    end

    # Providers the account has a key of (OpenRouter: a key that is turned on).
    def ready_providers(account)
      providers = CrmAiProviderKey.where(account_id: account.id, provider: KEY_PROVIDERS).distinct.pluck(:provider)
      providers << OPENROUTER if CrmAiVoiceKey.usable.exists?(account_id: account.id, provider: OPENROUTER)
      providers
    end

    # The saved key of a provider (api_key and api_base_url), or nil. With several, the one in the list
    # of the account with this model, else the first one in the list, else the first one saved.
    # OpenRouter's only while it is turned on.
    def key_for(account, provider, model = nil)
      return unless PROVIDERS.include?(provider)

      keys = provider == OPENROUTER ? CrmAiVoiceKey.usable : CrmAiProviderKey
      keys = keys.where(account_id: account.id, provider: provider).order(:id).limit(2).to_a
      return keys.first if keys.size < 2

      Crm::Ai::AccountChain.new(account).key_for(provider, model) || keys.first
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

  # key: one of the saved keys of the provider, when it has several (Crm::Ai::AccountChain).
  def initialize(account, provider:, model:, key: nil)
    @account = account
    @chosen_provider = provider
    @model = model.presence
    @key = key if key
  end

  def provider
    @chosen_provider if PROVIDERS.include?(@chosen_provider)
  end

  # True when a provider and a model were chosen and the account has that provider's key.
  # Never exposes the key.
  def configured?
    provider.present? && model.present? && key.present?
  end

  # The CrmAiProviderKey or CrmAiVoiceKey record, or nil.
  def key
    return @key if defined?(@key)

    @key = provider && self.class.key_for(@account, provider, model)
  end

  # The same key with the same model.
  def same?(other)
    key == other.key && model == other.model
  end

  # The provider refused its key a moment ago.
  def resting?
    key.present? && key.resting?
  end

  # What the call said about the key (result: Crm::Ai::Result).
  def remember(result)
    return if key.nil?

    key.works! if result.ok?
    key.refused!(result.error_code) if result.refused?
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
    code = provider == OPENROUTER ? openrouter_test : call_test
    code.nil? ? key.works! : mark_refused(code)
    code
  end

  private

  def mark_refused(code)
    key.refused!(code) if key && Crm::Ai::Errors::REFUSED.include?(code)
  end

  def call_test
    llm = chat
    return 'provider_missing' if llm.nil?

    llm.with_max_output_tokens(options.output_limit(CONNECTION_TEST_TOKENS))
    llm.ask(CONNECTION_TEST_PROMPT)
    nil
  rescue *Crm::Ai::Errors::PROVIDER => e
    Rails.logger.warn("CRM AI connection test failed for account #{@account.id}: #{Crm::Ai::Errors.log_detail(e)}")
    e.is_a?(EndpointBlocked) ? 'endpoint_blocked' : Crm::Ai::Errors.code_for(e)
  end

  def openrouter_test
    return 'provider_missing' unless configured?

    code = Crm::Ai::Voice::Openrouter.new(key.api_key).test_connection
    code && OPENROUTER_TEST_CODES.fetch(code, 'provider_unavailable')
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
