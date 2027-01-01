# Single entry point for CRM AI calls (agents, routers, reply suggestions...).
#
#   client = Crm::Ai::Client.new(account: account, feature: 'agent', source: ai_agent, conversation: conversation,
#                                agent: ai_agent)
#   result = client.chat(prompt: 'Hi', system: 'You are...', tools: [MyTool], temperature: 0.2, max_tokens: 500)
#   result.ok? ? result.content : (result.blocked_reason || result.error_code)
#
# A user message may carry images: [Crm::Ai::Photo], sent with its text.
#
# The provider and model are the ones of the AI agent: agent:, else the agent that
# answers in the conversation. Without one, the main AI of the account
# (see Crm::Ai::AccountProvider.resolve). A screen that picks its own provider
# and model (the Configuração inicial assistant) passes provider: (a
# Crm::Ai::AccountProvider); the account key, the switch and the budget still apply.
# reserves: false: only that one answers, for work not worth the price of another.
#
# Before calling it checks, in order: AI enabled for the account, the
# account's own key of that provider, and, when the account set a monthly budget,
# the budget left for a conservative estimate of the call. Blocked calls never reach the provider.
# A call that talks to or reads the customer (CUSTOMER_FEATURES) in a conversation
# whose contact has the AI blocked (CrmContactAiBlock) is refused too, without a
# usage row: a last safety net behind the checks of each flow.
#
# When the AI chosen fails, the reserves of the account answer, in order (Crm::Ai::AccountChain),
# each one with its own budget check and usage row. Not after a tool ran, which would do twice what
# it does (save, schedule, move...), nor for a text the provider refused.
# Every attempt records one CrmAiUsage row (tokens, estimated cost, latency,
# status); prompt and response text are never stored. Provider errors become a
# failure result; only programming errors (bad arguments) raise.
class Crm::Ai::Client
  include Crm::Ai::ProviderAnswer
  include Crm::Ai::Reserves

  DEFAULT_OUTPUT_TOKENS = 1_000
  CHARS_PER_TOKEN = 3
  TOKENS_PER_TOOL = 200
  ROLES = %w[system user assistant].freeze
  # What answers, routes or reads the customer on its own. Help for the team
  # (reply suggestion, summary, transcription, label suggestion...) is not here.
  CUSTOMER_FEATURES = %w[agent router faq_answer classify_reply voice_reply voice_call web_search image_creation video_creation
                         contact_memory agent_consult].freeze
  BLOCKED_STATUSES = {
    disabled: 'blocked_disabled', over_budget: 'blocked_budget', provider_missing: 'blocked_provider'
  }.freeze

  attr_reader :account, :feature

  # Why no AI of the account can run now, or nil when the main AI or an agent
  # can. For screens and jobs that are not about one conversation.
  def self.account_blocked_reason(account, provider_ready: Crm::Ai::AccountProvider.any_ready?(account))
    new(account: account, feature: 'agent').reason_with(provider_ready)
  end

  def initialize(account:, feature:, source: nil, conversation: nil, agent: nil, provider: nil, reserves: true) # rubocop:disable Metrics/ParameterLists
    raise ArgumentError, 'account is required' if account.nil?
    raise ArgumentError, "invalid feature: #{feature.inspect}" unless CrmAiUsage::FEATURE_FORMAT.match?(feature.to_s)
    raise ArgumentError, 'conversation of another account' if conversation && conversation.account_id != account.id
    raise ArgumentError, 'agent of another account' if agent && agent.account_id != account.id

    @account = account
    @feature = feature.to_s
    @source = source
    @conversation = conversation
    @agent = agent
    @provider = provider
    @reserves = reserves
  end

  def settings
    @settings ||= CrmAiSetting.for(account)
  end

  def budget
    @budget ||= Crm::Ai::Budget.new(account, settings: settings)
  end

  def provider
    @provider ||= Crm::Ai::AccountProvider.resolve(account, agent: @agent, conversation: @conversation, settings: settings)
  end

  # Why a call would be blocked right now (:disabled, :provider_missing,
  # :over_budget), or nil. Records nothing, so callers can
  # check before building a prompt. The AI agents module off counts as :disabled.
  def blocked_reason(estimated_cents = 0)
    reason_with(provider.configured?, estimated_cents)
  end

  def reason_with(provider_ready, estimated_cents = 0)
    return :disabled unless settings.enabled? && AccountModules.enabled?(account, 'ai_agents')
    return :provider_missing unless provider_ready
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
    return Crm::Ai::Result.blocked(:contact_ai_blocked, usage: nil) if contact_ai_blocked?

    with_reserves(candidates_for(request)) do
      reason, reservation = reserve(estimate_cents(request))
      next blocked(reason) if reason

      call_provider(request, reservation)
    end
  end

  private

  def contact_ai_blocked?
    CUSTOMER_FEATURES.include?(feature) && Crm::AiAgents.contact_ai_blocked?(@conversation)
  end

  # Budget check and reservation in one step, under a row lock on the account
  # settings: the estimate is saved as a 'pending' usage row (it counts as
  # spent), so calls running at the same time see each other and cannot pass
  # the ceiling together. The row gets the real cost when the call ends.
  def reserve(estimated_cents)
    return [blocked_reason(estimated_cents), nil] unless settings.persisted?

    settings.with_lock do
      budget.reload
      reason = blocked_reason(estimated_cents)
      next [reason, nil] if reason

      [nil, CrmAiUsage.create!(usage_identity.merge(status: 'pending', cost_cents: estimated_cents))]
    end
  end

  def call_provider(request, reservation)
    llm = nil
    with_failures(reservation, -> { llm }) do |started|
      llm = build_chat(request)
      first_new_message = llm.messages.length
      response = send_request(llm, request[:prompt])
      answer = { content: text_of(response), tool_calls: tool_calls_since(llm, first_new_message) }
      finish(answer, llm: llm, response: response, latency_ms: elapsed_ms(started), reservation: reservation)
    end
  ensure
    @tool_ran = request[:tools].any? && llm.present? && llm.messages.any?(&:tool_call?)
  end

  # Runs one provider call: its errors become a failure result, recorded with
  # the tokens spent until then (current_llm).
  def with_failures(reservation, current_llm = -> {})
    started = monotonic_now
    yield started
  rescue *Crm::Ai::Errors::PROVIDER => e
    Rails.logger.warn("CRM AI #{feature} call failed for account #{account.id}: #{Crm::Ai::Errors.log_detail(e)}")
    usage = record_usage('error', llm: current_llm.call, error_code: Crm::Ai::Errors.code_for(e), latency_ms: elapsed_ms(started),
                                  reservation: reservation)
    Crm::Ai::Result.failure(usage.error_code, usage: usage, refused: Crm::Ai::Errors.refused?(e))
  rescue StandardError
    release(reservation)
    raise
  end

  # A model that spends its whole output limit thinking (Gemini with a low limit) answers without a text and
  # without an error. That is no answer, though the tokens were spent and are charged.
  def finish(answer, **details)
    if answer[:content].blank? && answer[:tool_calls].empty?
      usage = record_usage('error', error_code: Crm::Ai::Errors::EMPTY_REPLY, **details)
      return Crm::Ai::Result.failure(usage.error_code, usage: usage)
    end

    Crm::Ai::Result.success(**answer, usage: record_usage('ok', **details))
  end

  # Programming errors still raise, but never leave the estimate reserved.
  def release(reservation)
    reservation.update!(status: 'error', error_code: 'internal', cost_cents: 0) if reservation&.status == 'pending'
  end

  def build_chat(request)
    llm = provider.chat
    raise RubyLLM::ConfigurationError, 'provider unavailable' if llm.nil?

    configure_chat(llm, request)
    request[:history].each { |message| llm.add_message(llm_message(message)) }
    llm
  end

  def llm_message(message)
    { role: message[:role].to_sym, content: message[:content], attachments: message[:images].map(&:attachment).presence }.compact
  end

  def configure_chat(llm, request)
    llm.with_instructions(request[:system].to_s) if request[:system].present?
    llm.with_tools(*request[:tools]) if request[:tools].any?
    temperature = provider.options.temperature(request[:temperature])
    llm.with_temperature(temperature) unless temperature.nil?
    llm.with_max_output_tokens(provider.options.output_limit(request[:max_tokens].to_i)) if request[:max_tokens].present?
  end

  def send_request(llm, prompt)
    prompt.present? ? llm.ask(prompt.to_s) : llm.complete
  end

  def blocked(reason)
    usage = record_usage(BLOCKED_STATUSES.fetch(reason), error_code: reason.to_s)
    budget.limit_reached! if reason == :over_budget
    Crm::Ai::Result.blocked(reason, usage: usage)
  end

  def record_usage(status, llm: nil, response: nil, error_code: nil, latency_ms: nil, reservation: nil) # rubocop:disable Metrics/ParameterLists
    input_tokens, output_tokens, *cached = token_counts(llm, response)
    model = usage_identity[:model]
    cost = model ? cost_of(model, input_tokens, output_tokens, *cached) : 0
    attributes = { input_tokens: input_tokens, output_tokens: output_tokens, cost_cents: cost, status: status,
                   error_code: error_code, latency_ms: latency_ms }
    usage = reservation ? reservation.tap { |row| row.update!(attributes) } : CrmAiUsage.create!(usage_identity.merge(attributes))
    budget.reload.check_threshold! if cost.positive?
    usage
  end

  # cache_read and cache_write: the part of the input that went through the provider's cache.
  def cost_of(model, input_tokens, output_tokens, cache_read = 0, cache_write = 0)
    Crm::Ai::Pricing.cost_cents(model: model, input_tokens: input_tokens, output_tokens: output_tokens,
                                cache_read_tokens: cache_read, cache_write_tokens: cache_write)
  end

  def usage_identity
    configured = provider.configured?
    { account: account, feature: feature, source_type: source_type, source_id: source_id, conversation_id: @conversation&.id,
      provider: (provider.provider if configured), model: (provider.model if configured),
      background_run_id: CrmAiBackgroundRun.current_id }
  end

  def normalize_messages(messages)
    Array(messages).map do |message|
      message = message.to_h.symbolize_keys
      role = message[:role].to_s
      raise ArgumentError, "invalid message role: #{role.inspect}" unless ROLES.include?(role)

      { role: role, content: message[:content].to_s, images: Array(message[:images]) }
    end
  end

  def estimate_cents(request)
    return 0 unless settings.enabled? && provider.configured?

    input_tokens = (request_chars(request) / CHARS_PER_TOKEN) + (request[:tools].size * TOKENS_PER_TOOL) +
                   request[:history].flat_map { |message| message[:images] }.sum(&:estimated_tokens)
    output_tokens = (request[:max_tokens].presence&.to_i || DEFAULT_OUTPUT_TOKENS) + provider.options.reasoning_tokens
    Crm::Ai::Pricing.estimate_cents(model: provider.model, input_tokens: input_tokens, output_tokens: output_tokens)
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
end
