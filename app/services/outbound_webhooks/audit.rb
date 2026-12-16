# Records the webhooks Chatwoot sends, for the Super Admin audit.
# Writing the audit must never stop or change a delivery, so every error here is only logged.
class OutboundWebhooks::Audit
  KINDS = %w[account_webhook openbot_webhook api_inbox_webhook agent_bot_webhook
             automation_webhook macro_webhook installation_webhook].freeze

  ATTEMPT_UPDATE = Arel.sql(<<~SQL.squish)
    attempts = outbound_webhook_deliveries.attempts + 1,
    state = EXCLUDED.state,
    http_status = EXCLUDED.http_status,
    error_type = EXCLUDED.error_type,
    duration_ms = EXCLUDED.duration_ms,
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

  # Saves one attempt. Attempts with the same delivery id share one row.
  def attempt(state, started_at: nil, http_status: nil, error: nil)
    self.class.safely do
      OutboundWebhookDelivery.upsert( # rubocop:disable Rails/SkipsModelValidations
        row(state, http_status || http_status_from(error), error&.class&.name, elapsed_ms(started_at)),
        unique_by: :delivery_id, on_duplicate: ATTEMPT_UPDATE, record_timestamps: false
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
