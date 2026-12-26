class Webhooks::Trigger
  SUPPORTED_ERROR_HANDLE_EVENTS = %w[message_created message_updated].freeze
  RETRYABLE_AGENT_BOT_STATUSES = [429, 500].freeze

  class RetryableError < StandardError
    attr_reader :status

    def initialize(status:, message:)
      @status = status
      super(message)
    end
  end

  def initialize(url, payload, webhook_type, secret: nil, delivery_id: nil)
    @url = url
    @payload = payload
    @webhook_type = webhook_type
    @secret = secret
    @delivery_id = delivery_id
  end

  def self.execute(url, payload, webhook_type, secret: nil, delivery_id: nil)
    new(url, payload, webhook_type, secret: secret, delivery_id: delivery_id).execute
  end

  def execute
    started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    status = perform_request
    audit_attempt(:delivered, started_at, http_status: status)
  rescue StandardError => e
    if retryable_agent_bot_error?(e)
      audit_attempt(:retrying, started_at, error: e)
      raise RetryableError.new(status: http_status(e), message: "HTTP #{http_status(e)}")
    end

    audit_attempt(:failed, started_at, error: e)
    handle_failure(e)
  end

  def handle_failure(error)
    handle_error(error)
    Rails.logger.warn("[Webhook] delivery=#{@delivery_id} failed #{error.class.name}")
  end

  private

  def perform_request
    body = @payload.to_json
    @sent = { headers: request_headers(body), body: body }
    SafeFetch.fetch(
      @url,
      method: :post,
      body: body,
      headers: @sent[:headers],
      open_timeout: webhook_timeout,
      read_timeout: webhook_timeout,
      validate_content_type: false
    ) do |response|
      @answer = OutboundWebhooks::Audit.response_from(response)
      response.try(:status)
    end
  end

  def audit_attempt(state, started_at, http_status: nil, error: nil)
    @audit ||= OutboundWebhooks::Audit.new(kind: OutboundWebhooks::Audit.kind_for(@webhook_type, @payload),
                                           url: @url, payload: @payload, delivery_id: @delivery_id)
    @audit.attempt(state, started_at: started_at, http_status: http_status, error: error,
                          exchange: { request: @sent, response: @answer })
  end

  def request_headers(body)
    headers = { 'Content-Type' => 'application/json', 'Accept' => 'application/json' }
    headers['X-Chatwoot-Delivery'] = @delivery_id if @delivery_id.present?
    if @secret.present?
      ts = Time.now.to_i.to_s
      headers['X-Chatwoot-Timestamp'] = ts
      headers['X-Chatwoot-Signature'] = "sha256=#{OpenSSL::HMAC.hexdigest('SHA256', @secret, "#{ts}.#{body}")}"
    end
    headers
  end

  def handle_error(error)
    return unless SUPPORTED_ERROR_HANDLE_EVENTS.include?(@payload[:event])
    return unless message

    case @webhook_type
    when :agent_bot_webhook
      update_conversation_status(message)
    when :api_inbox_webhook
      update_message_status(error)
    end
  end

  def update_conversation_status(message)
    conversation = message.conversation
    return unless conversation&.pending?
    return if conversation&.account&.keep_pending_on_bot_failure

    return if Conversations::PendingRule.passed_to_team?(conversation)
    return wait_for_team(conversation) if Conversations::PendingRule.applies_to?(conversation)

    conversation.open!
    create_agent_bot_error_activity(conversation, 'error_moved_to_open')
  end

  # It stays pending until a person takes it.
  def wait_for_team(conversation)
    conversation.bot_handoff!
    create_agent_bot_error_activity(conversation, 'error_waiting_for_team')
  end

  def create_agent_bot_error_activity(conversation, key)
    content = I18n.t("conversations.activity.agent_bot.#{key}")
    Conversations::ActivityMessageJob.perform_later(conversation, activity_message_params(conversation, content))
  end

  def activity_message_params(conversation, content)
    {
      account_id: conversation.account_id,
      inbox_id: conversation.inbox_id,
      message_type: :activity,
      content: content
    }
  end

  def update_message_status(error)
    Messages::StatusUpdateService.new(message, 'failed', error.message).perform
  end

  def message
    return if message_id.blank?

    if defined?(@message)
      @message
    else
      @message = Message.find_by(id: message_id)
    end
  end

  def message_id
    @payload[:id]
  end

  def webhook_timeout
    raw_timeout = GlobalConfig.get_value('WEBHOOK_TIMEOUT')
    timeout = raw_timeout.presence&.to_i

    timeout&.positive? ? timeout : 5
  end

  def retryable_agent_bot_error?(error)
    @webhook_type == :agent_bot_webhook && RETRYABLE_AGENT_BOT_STATUSES.include?(http_status(error))
  end

  def http_status(error)
    return unless error.is_a?(SafeFetch::HttpError)

    error.message.to_s[/\A(\d{3})\b/, 1]&.to_i
  end
end
