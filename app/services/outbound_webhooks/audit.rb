# Records the webhooks Chatwoot sends, for the Super Admin audit, with their content (secrets filtered).
# Writing the audit must never stop or change a delivery, so every error here is only logged.
class OutboundWebhooks::Audit
  KINDS = %w[account_webhook openbot_webhook api_inbox_webhook agent_bot_webhook
             automation_webhook macro_webhook installation_webhook meta_capi].freeze

  MAX_ATTEMPTS_KEPT = 10

  ATTEMPT_UPDATE = Arel.sql(<<~SQL.squish)
    attempts = outbound_webhook_deliveries.attempts + 1,
    state = EXCLUDED.state,
    http_status = EXCLUDED.http_status,
    error_type = EXCLUDED.error_type,
    duration_ms = EXCLUDED.duration_ms,
    request_data = COALESCE(EXCLUDED.request_data, outbound_webhook_deliveries.request_data),
    attempts_data = jsonb_path_query_array(
      COALESCE(outbound_webhook_deliveries.attempts_data, '[]'::jsonb) || COALESCE(EXCLUDED.attempts_data, '[]'::jsonb),
      '$[last - #{MAX_ATTEMPTS_KEPT - 1} to last]'
    ),
    updated_at = EXCLUDED.updated_at
  SQL

  class << self
    # The retries are over: the last attempt stays, the delivery is marked as failed.
    def give_up(delivery_id)
      return if delivery_id.blank?

      safely do
        deliveries = OutboundWebhookDelivery.where(delivery_id: delivery_id)
        failed = OutboundWebhookDelivery.states[:failed]
        deliveries.update_all(state: failed, updated_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
      end
    end

    # Automations, macros and the installation webhook reuse the account webhook type; their events tell them apart.
    def kind_for(webhook_type, payload)
      return webhook_type.to_s unless webhook_type.to_s == 'account_webhook'

      event = value_for(payload, :event).to_s
      return 'automation_webhook' if event.start_with?('automation_event.')
      return 'macro_webhook' if event == 'macro.executed'
      return 'installation_webhook' if event == 'account_created'

      'account_webhook'
    end

    def safely
      yield
    rescue StandardError => e
      Rails.logger.warn("Outbound webhook audit could not write (#{e.class.name})")
      nil
    end

    # The answer of one attempt, from the fetch result or from the refused-answer error.
    def response_from(result)
      return if result.nil?

      { status: result.try(:status), headers: result.try(:headers), content_type: result.try(:content_type),
        body: result.try(:tempfile)&.read(WebhookAudits::Content::MAX_RESPONSE_BYTES + 1) }
    end

    def error_response(error)
      return unless error.is_a?(SafeFetch::HttpError)

      { status: error.status, headers: error.response_headers, body: error.response_body }
    end

    # Payloads come with symbol or string keys, depending on the job that sends them.
    def value_for(payload, key)
      return unless payload.respond_to?(:key?)

      payload.key?(key) ? payload[key] : payload[key.to_s]
    end
  end

  # A delivery without an id (macros, automations, installation) gets one here, so all its attempts share a row.
  def initialize(kind:, url:, payload:, delivery_id:, account_id: nil)
    @kind = kind.to_s
    @url = url
    @payload = payload
    @delivery_id = delivery_id.to_s.first(64).presence || SecureRandom.uuid
    @account_id = account_id
  end

  # Saves one attempt. Attempts with the same delivery id share one row; the last MAX_ATTEMPTS_KEPT keep their content.
  # exchange: { request: { headers:, body: } as sent, response: { status:, headers:, body:, content_type: } as answered }.
  def attempt(state, started_at: nil, http_status: nil, error: nil, exchange: {})
    self.class.safely do
      status = http_status || http_status_from(error)
      values = row(state, status, error&.class&.name, elapsed_ms(started_at))
      response = exchange[:response] || self.class.error_response(error)
      values.merge!(content(state, error, values, exchange[:request], response))
      OutboundWebhookDelivery.upsert( # rubocop:disable Rails/SkipsModelValidations
        values, unique_by: :delivery_id, on_duplicate: ATTEMPT_UPDATE, record_timestamps: false
      )
    end
  end

  private

  def row(state, http_status, error_type, duration_ms)
    now = Time.current
    {
      delivery_id: @delivery_id, kind: @kind.first(30), event: dig(:event).to_s.first(80).presence,
      account_id: @account_id || account_id_from_payload, host: host, state: OutboundWebhookDelivery.states.fetch(state.to_s),
      http_status: http_status, error_type: error_type, duration_ms: duration_ms, attempts: 1, created_at: now, updated_at: now
    }
  end

  # Raw content of the attempt, with secrets filtered.
  def content(state, error, values, request, response)
    headers = WebhookAudits::Content.headers(request&.dig(:headers))
    request_data = {
      'method' => 'POST', 'url' => WebhookAudits::Content.url(@url), 'headers' => headers,
      'body' => WebhookAudits::Content.body(request&.dig(:body), content_type: headers['Content-Type'])
    }
    attempt_data = {
      'at' => values[:updated_at].iso8601(3), 'state' => state.to_s, 'http_status' => values[:http_status], 'duration_ms' => values[:duration_ms],
      'error' => WebhookAudits::Content.error(error), 'request_headers' => headers, 'response' => response_data(response)
    }.compact
    { request_data: request ? request_data : nil, attempts_data: [attempt_data] }
  end

  def response_data(response)
    return if response.blank?

    headers = WebhookAudits::Content.headers(response[:headers])
    content_type = response[:content_type] || headers.find { |name, _| name.casecmp?('content-type') }&.last
    body = response[:body] && WebhookAudits::Content.body(response[:body], content_type: content_type,
                                                                           limit: WebhookAudits::Content::MAX_RESPONSE_BYTES)
    { 'status' => response[:status], 'headers' => headers, 'body' => body }.compact
  end

  # Most payloads carry the account at the top; typing events only inside the conversation.
  def account_id_from_payload
    return dig(:id) if @kind == 'installation_webhook'

    dig(:account, :id) || dig(:account_id) || dig(:conversation, :account, :id)
  end

  def dig(*keys)
    keys.reduce(@payload) { |value, key| self.class.value_for(value, key) }
  end

  # Only the host: paths and query strings often carry tokens.
  def host
    URI.parse(@url.to_s).host.presence&.first(255)
  rescue URI::Error
    nil
  end

  def http_status_from(error)
    return unless error.is_a?(SafeFetch::HttpError)

    error.message.to_s[/\A(\d{3})\b/, 1]&.to_i
  end

  def elapsed_ms(started_at)
    return if started_at.blank?

    ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at) * 1000).round
  end
end
