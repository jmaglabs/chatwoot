class Captain::JevClient
  include Integrations::LlmInstrumentationConstants

  DEFAULT_MODEL = 'typesafe/jev-1.14'.freeze
  ENDPOINT = 'https://openrouter.ai/api'.freeze
  SYSTEM_ONE_PATH = '/v1/systemone'.freeze

  # The account saved no OpenRouter key (Configurações > Inteligência artificial).
  class KeyMissing < StandardError; end

  class HTTPError < StandardError
    attr_reader :status, :retry_after

    def initialize(response)
      @status = response.status
      @retry_after = response.headers['retry-after']&.to_i
      super("Jev request failed with status #{status}: #{response.body}")
    end
  end

  def initialize(account_id:, feature:, conversation_id: nil)
    @account_id = account_id
    @conversation_id = conversation_id
    @feature = feature
  end

  def self.request_body(model:, state:, questions:)
    { model: model, state: state, questions: questions }.to_json
  end

  # The OpenRouter key of the account. There is no instance-wide key.
  def self.api_key(account_id)
    CrmAiSetting.find_by(account_id: account_id)&.openrouter_api_key.presence
  end

  def self.configured?(account_id)
    api_key(account_id).present?
  end

  def self.endpoint
    "#{ENDPOINT}#{SYSTEM_ONE_PATH}"
  end

  # "Testar" on the settings page: a free call that only checks the key.
  # Returns nil when the key works, or an error code (as Crm::Ai::Errors).
  def self.test_key(api_key)
    return 'provider_missing' if api_key.blank?

    response = Faraday.new(request: { open_timeout: 3, timeout: 10 }).get("#{ENDPOINT}/v1/key") do |request|
      request.headers['Authorization'] = "Bearer #{api_key}"
    end
    return if response.success?

    [401, 403].include?(response.status) ? 'unauthorized' : 'provider_unavailable'
  rescue Faraday::TimeoutError
    'timeout'
  rescue Faraday::Error
    'connection_failed'
  end

  def call(body:)
    raise KeyMissing, 'OpenRouter key missing' if api_key.nil?

    trace_jev_call(body) do
      response = connection.post(self.class.endpoint, body)
      raise HTTPError, response unless response.success?

      data = JSON.parse(response.body)
      yield(data) if block_given?
      data
    end
  end

  private

  def api_key
    @api_key ||= self.class.api_key(@account_id)
  end

  def trace_jev_call(body, &)
    return yield unless ChatwootApp.otel_enabled?

    traced_jev_call(body, &)
  end

  # Tracing is best-effort: a tracing failure must not block the Jev call or discard a response that already used provider credit.
  def traced_jev_call(body, &)
    outcome = {}
    OpentelemetryConfig.tracer.in_span("llm.jev.#{@feature}", kind: :client) do |span|
      request_model = JSON.parse(body).fetch('model')
      set_request_attributes(span, body)
      call_in_span(span, outcome, &)
      set_response_attributes(span, outcome[:result], request_model)
    end
    outcome[:result]
  rescue StandardError => e
    raise outcome[:error] if outcome.key?(:error)

    ChatwootExceptionTracker.new(e).capture_exception
    outcome.key?(:result) ? outcome[:result] : yield
  end

  def call_in_span(span, outcome)
    outcome[:result] = yield
  rescue StandardError => e
    outcome[:error] = e
    span.status = OpenTelemetry::Trace::Status.error(e.message)
    raise
  end

  def set_request_attributes(span, body)
    span.set_attribute(ATTR_LANGFUSE_OBSERVATION_TYPE, 'generation')
    span.set_attribute(ATTR_LANGFUSE_OBSERVATION_INPUT, body)
    span.set_attribute(ATTR_LANGFUSE_USER_ID, @account_id.to_s)
    span.set_attribute(ATTR_LANGFUSE_TAGS, [@feature].to_json)
    span.set_attribute(ATTR_LANGFUSE_SESSION_ID, "#{@account_id}_#{@conversation_id}") if @conversation_id
  end

  def set_response_attributes(span, result, request_model)
    usage = result['usage'] || {}
    span.set_attribute(ATTR_LANGFUSE_OBSERVATION_OUTPUT, result.to_json)
    span.set_attribute(ATTR_LANGFUSE_OBSERVATION_MODEL_NAME, result['model'] || request_model)
    span.set_attribute(ATTR_GEN_AI_USAGE_INPUT_TOKENS, usage['input_tokens']) if usage['input_tokens']
    span.set_attribute(ATTR_GEN_AI_USAGE_OUTPUT_TOKENS, usage['output_tokens']) if usage['output_tokens']
    span.set_attribute(ATTR_LANGFUSE_OBSERVATION_COST_DETAILS, { total: usage['cost'] }.to_json) if usage['cost'].is_a?(Numeric)
  end

  def connection
    Faraday.new do |client|
      client.options.open_timeout = 3
      client.options.timeout = 15
      client.headers['Authorization'] = "Bearer #{api_key}"
      client.headers['Content-Type'] = 'application/json'
    end
  end
end
