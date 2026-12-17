# Sends one Chatwoot event to a webhook whose signing secret was pasted by the user.
#
# Body: the usual Chatwoot payload. Webhooks created with the old OpenBot format keep their body:
# { "type": <event>, "occurredAt": <ISO 8601>, "data": <Chatwoot payload> }.
# Headers, both signed with the same secret and timestamp, so a generic receiver and an OpenBot routine both work:
# - Chatwoot: X-Chatwoot-Delivery, X-Chatwoot-Timestamp and
#   X-Chatwoot-Signature = "sha256=" + HMAC-SHA256(secret, "<timestamp>.<raw body>");
# - OpenBot: x-openbot-timestamp, x-openbot-delivery-id and
#   x-openbot-signature = "sha256=" + HMAC-SHA256(secret, "<timestamp>.<delivery id>.<raw body>").
# Each attempt signs again with a new timestamp and keeps the same delivery id, so the receiver can drop duplicates.
class Webhooks::OpenbotDelivery
  MAX_BODY_BYTES = 524_288
  MAX_TEXT_LENGTH = 20_000
  RETRYABLE_STATUSES = [408, 425, 429].freeze
  CONVERSATION_KEYS = %w[id display_id inbox_id status].freeze
  IDENTIFIER_KEYS = %w[event id account inbox sender message_type created_at].freeze

  class RetryableError < StandardError; end

  def initialize(webhook, payload, delivery_id:, occurred_at:)
    @webhook = webhook
    @payload = payload.to_h.deep_stringify_keys
    @delivery_id = delivery_id
    @occurred_at = occurred_at
  end

  def perform
    @started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    audit(:delivered, http_status: send_request)
  rescue SafeFetch::Error => e
    retry_later(e) if retryable?(e)

    audit(:failed, error: e)
    log_failure(e)
  end

  def request_body
    return @payload.to_json unless @webhook.format_openbot?

    [@payload, trimmed(@payload), identifiers(@payload)].each_with_index do |data, index|
      body = envelope(index.zero? ? data : data.merge('truncated' => true)).to_json
      return body if body.bytesize <= MAX_BODY_BYTES
    end
    envelope('event' => @payload['event'], 'truncated' => true).to_json
  end

  def request_headers(body)
    timestamp = Time.now.to_i.to_s
    {
      'Content-Type' => 'application/json',
      'Accept' => 'application/json',
      'X-Chatwoot-Delivery' => @delivery_id,
      'X-Chatwoot-Timestamp' => timestamp,
      'X-Chatwoot-Signature' => "sha256=#{sign("#{timestamp}.#{body}")}",
      'x-openbot-timestamp' => timestamp,
      'x-openbot-delivery-id' => @delivery_id,
      'x-openbot-signature' => "sha256=#{sign("#{timestamp}.#{@delivery_id}.#{body}")}"
    }
  end

  private

  def send_request
    body = request_body
    @sent = { headers: request_headers(body), body: body }
    SafeFetch.fetch(
      @webhook.url,
      method: :post,
      body: body,
      headers: @sent[:headers],
      open_timeout: timeout,
      read_timeout: timeout,
      validate_content_type: false
    ) do |response|
      @answer = OutboundWebhooks::Audit.response_from(response)
      response.try(:status)
    end
  end

  def sign(data)
    OpenSSL::HMAC.hexdigest('SHA256', @webhook.secret, data)
  end

  def retryable?(error)
    return true if error.is_a?(SafeFetch::FetchError)

    error.is_a?(SafeFetch::HttpError) && retryable_status?(http_status(error))
  end

  def retry_later(error)
    audit(:retrying, error: error)
    raise RetryableError, failure_detail(error)
  end

  def audit(state, http_status: nil, error: nil)
    @audit ||= OutboundWebhooks::Audit.new(kind: audit_kind, url: @webhook.url, payload: @payload,
                                           delivery_id: @delivery_id, account_id: @webhook.account_id)
    @audit.attempt(state, started_at: @started_at, http_status: http_status, error: error,
                          exchange: { request: @sent, response: @answer })
  end

  def audit_kind
    @webhook.format_openbot? ? :openbot_webhook : OutboundWebhooks::Audit.kind_for(:account_webhook, @payload)
  end

  def envelope(data)
    { type: @payload['event'], occurredAt: @occurred_at, data: data }
  end

  # Drops e-mail bodies kept in content_attributes and cuts very long texts.
  def trimmed(value)
    case value
    when Hash then value.except('content_attributes').transform_values { |item| trimmed(item) }
    when Array then value.map { |item| trimmed(item) }
    when String then value.length > MAX_TEXT_LENGTH ? value[0, MAX_TEXT_LENGTH] : value
    else value
    end
  end

  def identifiers(data)
    conversation = data['conversation'].is_a?(Hash) ? data['conversation'].slice(*CONVERSATION_KEYS) : nil
    data.slice(*IDENTIFIER_KEYS).merge('conversation' => conversation).compact
  end

  def retryable_status?(status)
    status.present? && (status >= 500 || RETRYABLE_STATUSES.include?(status))
  end

  def http_status(error)
    error.message.to_s[/\A(\d{3})\b/, 1]&.to_i
  end

  def timeout
    configured = GlobalConfig.get_value('WEBHOOK_TIMEOUT').presence&.to_i
    configured&.positive? ? configured : 5
  end

  # A remote reason phrase or network error may contain a private URL.
  def failure_detail(error)
    status = http_status(error) if error.is_a?(SafeFetch::HttpError)
    return error.class.name unless status

    [status, Rack::Utils::HTTP_STATUS_CODES[status]].compact.join(' ')
  end

  def log_failure(error)
    Rails.logger.warn("[Signed webhook] webhook=#{@webhook.id} delivery=#{@delivery_id} " \
                      "event=#{@payload['event']} not delivered: #{failure_detail(error)}")
  end
end
