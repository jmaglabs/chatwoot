# Single entry point for CRM AI calls (agents, routers, reply suggestions...).
#
#   client = Crm::Ai::Client.new(account: account, feature: 'agent', source: ai_agent, conversation: conversation)
#   result = client.chat(prompt: 'Hi', system: 'You are...', tools: [MyTool], temperature: 0.2, max_tokens: 500)
#   result.ok? ? result.content : (result.blocked_reason || result.error_code)
#
# Before calling it checks, in order: AI enabled for the account, a monthly
# budget set, a provider key registered in Super Admin, and the budget left for
# a conservative estimate of the call. Blocked calls never reach the provider.
# Every attempt records one CrmAiUsage row (tokens, estimated cost, latency,
# status); prompt and response text are never stored. Provider errors become a
# failure result; only programming errors (bad arguments) raise.
class Crm::Ai::Client
  DEFAULT_OUTPUT_TOKENS = 1_000
  CHARS_PER_TOKEN = 3
  TOKENS_PER_TOOL = 200
  ROLES = %w[system user assistant].freeze
  ERROR_CODES = [
    [RubyLLM::RateLimitError, 'rate_limited'],
    [RubyLLM::UnauthorizedError, 'unauthorized'],
    [RubyLLM::ForbiddenError, 'unauthorized'],
    [RubyLLM::PaymentRequiredError, 'payment_required'],
    [RubyLLM::ContextLengthExceededError, 'context_too_long'],
    [RubyLLM::ContentFilterError, 'content_filtered'],
    [RubyLLM::OverloadedError, 'provider_unavailable'],
    [RubyLLM::ServiceUnavailableError, 'provider_unavailable'],
    [RubyLLM::ServerError, 'provider_unavailable'],
    [RubyLLM::BadRequestError, 'bad_request'],
    [RubyLLM::ModelNotFoundError, 'model_not_found'],
    [RubyLLM::ConfigurationError, 'configuration'],
    [Faraday::TimeoutError, 'timeout'],
    [Timeout::Error, 'timeout'],
    [Faraday::ConnectionFailed, 'connection_failed']
  ].freeze
  PROVIDER_ERRORS = [
    RubyLLM::Error, RubyLLM::ModelNotFoundError, RubyLLM::ConfigurationError,
    Faraday::Error, Timeout::Error, JSON::ParserError
  ].freeze
  BLOCKED_STATUSES = {
    disabled: 'blocked_disabled', no_budget: 'blocked_budget',
    over_budget: 'blocked_budget', provider_missing: 'blocked_provider'
  }.freeze

  attr_reader :account, :feature

  def initialize(account:, feature:, source: nil, conversation: nil)
    raise ArgumentError, 'account is required' if account.nil?
    raise ArgumentError, "invalid feature: #{feature.inspect}" unless CrmAiUsage::FEATURE_FORMAT.match?(feature.to_s)
    raise ArgumentError, 'conversation of another account' if conversation && conversation.account_id != account.id

    @account = account
    @feature = feature.to_s
    @source = source
    @conversation = conversation
  end

  def settings
    @settings ||= CrmAiSetting.for(account)
  end

  def budget
    @budget ||= Crm::Ai::Budget.new(account, settings: settings)
  end

  def provider
    @provider ||= SupportTriage::Provider.new(account, provider: settings.provider, model: settings.model)
  end

  # Why a call would be blocked right now (:disabled, :no_budget,
  # :provider_missing, :over_budget), or nil. Records nothing, so callers can
  # check before building a prompt.
  def blocked_reason(estimated_cents = 0)
    return :disabled unless settings.enabled?
    return :no_budget if settings.monthly_budget_cents.blank?
    return :provider_missing unless provider.configured?
    return :over_budget unless budget.allowed?(estimated_cents)

    nil
  end

  # messages: [{ role: 'user'|'assistant'|'system', content: String }] history;
  # prompt: the new user message (optional when messages end with a user turn);
  # tools: RubyLLM::Tool classes or instances, run by RubyLLM during the call.
  def chat(messages: [], prompt: nil, system: nil, tools: [], temperature: nil, max_tokens: nil) # rubocop:disable Metrics/ParameterLists
    request = { history: normalize_messages(messages), prompt: prompt, system: system, tools: Array(tools),
                temperature: temperature, max_tokens: max_tokens }
    raise ArgumentError, 'messages or prompt is required' if request[:history].empty? && prompt.blank?

    reason = blocked_reason(estimate_cents(request))
    return blocked(reason) if reason

    call_provider(request)
  end

  private

  def call_provider(request)
    started = monotonic_now
    llm = nil
    llm = build_chat(request)
    first_new_message = llm.messages.length
    response = send_request(llm, request[:prompt])
    usage = record_usage('ok', llm: llm, response: response, latency_ms: elapsed_ms(started))
    Crm::Ai::Result.success(content: text_of(response), tool_calls: tool_calls_since(llm, first_new_message), usage: usage)
  rescue *PROVIDER_ERRORS => e
    Rails.logger.warn("CRM AI #{feature} call failed for account #{account.id}: #{e.class}")
    usage = record_usage('error', llm: llm, error_code: error_code_for(e), latency_ms: elapsed_ms(started))
    Crm::Ai::Result.failure(usage.error_code, usage: usage)
  end

  def build_chat(request)
    llm = provider.chat
    raise RubyLLM::ConfigurationError, 'provider unavailable' if llm.nil?

    configure_chat(llm, request)
    request[:history].each { |message| llm.add_message({ role: message[:role].to_sym, content: message[:content] }) }
    llm
  end

  def configure_chat(llm, request)
    llm.with_instructions(request[:system].to_s) if request[:system].present?
    llm.with_tools(*request[:tools]) if request[:tools].any?
    temperature = supported_temperature(request[:temperature])
    llm.with_temperature(temperature) unless temperature.nil?
    llm.with_max_output_tokens(request[:max_tokens].to_i) if request[:max_tokens].present?
  end

  def send_request(llm, prompt)
    prompt.present? ? llm.ask(prompt.to_s) : llm.complete
  end

  def supported_temperature(temperature)
    return if temperature.nil?

    Llm::Models.temperature_for(provider.model, temperature)
  rescue RubyLLM::ModelNotFoundError
    temperature
  end

  def blocked(reason)
    usage = record_usage(BLOCKED_STATUSES.fetch(reason), error_code: reason.to_s)
    Crm::Ai::Result.blocked(reason, usage: usage)
  end

  def record_usage(status, llm: nil, response: nil, error_code: nil, latency_ms: nil)
    input_tokens, output_tokens = token_counts(llm, response)
    model = provider.model if provider.configured?
    cost = model ? Crm::Ai::Pricing.cost_cents(model: model, input_tokens: input_tokens, output_tokens: output_tokens) : 0
    usage = CrmAiUsage.create!(
      account: account, feature: feature, source_type: source_type, source_id: source_id, conversation_id: @conversation&.id,
      provider: (provider.provider if provider.configured?), model: model, input_tokens: input_tokens, output_tokens: output_tokens,
      cost_cents: cost, status: status, error_code: error_code, latency_ms: latency_ms
    )
    budget.reload.check_threshold! if cost.positive?
    usage
  end

  def token_counts(llm, response)
    tokens = safe_tokens(llm)
    tokens = safe_tokens(response) if tokens.nil? || (tokens.input.nil? && tokens.output.nil?)
    [tokens&.input.to_i, tokens&.output.to_i]
  end

  def safe_tokens(object)
    object.tokens if object.respond_to?(:tokens)
  rescue StandardError
    nil
  end

  def text_of(response)
    content = response&.content
    content = content.text if content.respond_to?(:text)
    content&.to_s
  end

  def tool_calls_since(llm, index)
    llm.messages.drop(index).select(&:tool_call?).flat_map do |message|
      message.tool_calls.values.map { |call| { id: call.id, name: call.name, arguments: call.arguments } }
    end
  end

  def error_code_for(error)
    ERROR_CODES.find { |klass, _code| error.is_a?(klass) }&.last || 'provider_error'
  end

  def normalize_messages(messages)
    Array(messages).map do |message|
      message = message.to_h.symbolize_keys
      role = message[:role].to_s
      raise ArgumentError, "invalid message role: #{role.inspect}" unless ROLES.include?(role)

      { role: role, content: message[:content].to_s }
    end
  end

  def estimate_cents(request)
    return 0 unless settings.enabled? && provider.configured?

    input_tokens = (request_chars(request) / CHARS_PER_TOKEN) + (request[:tools].size * TOKENS_PER_TOOL)
    output_tokens = request[:max_tokens].presence&.to_i || DEFAULT_OUTPUT_TOKENS
    Crm::Ai::Pricing.cost_cents(model: provider.model, input_tokens: input_tokens, output_tokens: output_tokens)
  end

  def request_chars(request)
    request[:history].sum { |message| message[:content].length } + request[:prompt].to_s.length + request[:system].to_s.length
  end

  def source_type
    @source&.class&.name&.truncate(60, omission: '')
  end

  def source_id
    @source.id if @source.respond_to?(:id)
  end

  def monotonic_now
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end

  def elapsed_ms(started)
    ((monotonic_now - started) * 1000).round
  end
end
