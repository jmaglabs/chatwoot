class InboundWebhooks::RequestAudit
  CHANNELS = %w[twitter line telegram sms whatsapp whatsapp_qr waha instagram tiktok shopify stripe_app stripe firecrawl].freeze
  PROVIDERS = (CHANNELS + %w[email facebook integration twilio]).sort.freeze
  CHANNEL_PATH = %r{\A/(?:enterprise/)?webhooks/(#{CHANNELS.join('|')})(?:/[^/]+)*\z}
  TWILIO_PATH = %r{\A/twilio/(?:callback|delivery_status|voice/(?:status|conference_status|recording_status|call)/[^/]+)\z}
  MAILBOX_PATH = %r{\A/rails/action_mailbox/(?:mailgun|mandrill|postmark|relay|sendgrid)/inbound_emails\z}

  def initialize(app)
    @app = app
  end

  def call(env)
    provider = webhook_provider(env)
    return @app.call(env) unless provider

    delivery = InboundWebhooks::Audit.receive(provider, request_data(env))
    return @app.call(env) unless delivery

    with_delivery(delivery, env)
  end

  private

  def with_delivery(delivery, env)
    previous_id = ActiveSupport::IsolatedExecutionState[:inbound_webhook_delivery_id]
    ActiveSupport::IsolatedExecutionState[:inbound_webhook_delivery_id] = delivery.id
    status, headers, body = @app.call(env)
    body, response_data = response_data(status, headers, body)
    record_form_params(delivery, env)
    InboundWebhooks::Audit.respond(delivery, status, response_data: response_data, reason: env[InboundWebhooks::Reason::ENV_KEY])
    [status, headers, body]
  rescue StandardError => e
    status = ActionDispatch::ExceptionWrapper.status_code_for_exception(e.class.name)
    InboundWebhooks::Audit.respond(delivery, status, e)
    raise
  ensure
    ActiveSupport::IsolatedExecutionState[:inbound_webhook_delivery_id] = previous_id
  end

  # What arrived, with secrets filtered. The body is read up to the audit limit and the input is rewound for the app.
  def request_data(env)
    request = ActionDispatch::Request.new(env)
    {
      'method' => env['REQUEST_METHOD'],
      'url' => "#{request.scheme}://#{request.host_with_port}#{WebhookAudits::Content.path(env['PATH_INFO'], env['QUERY_STRING'])}",
      'ip' => request.remote_ip,
      'headers' => WebhookAudits::Content.headers(request_headers(env)),
      'body' => WebhookAudits::Content.body(read_body(env), content_type: env['CONTENT_TYPE'], size: env['CONTENT_LENGTH'].presence&.to_i)
    }
  rescue StandardError => e
    Rails.logger.warn("Inbound webhook audit could not read the request (#{e.class.name})")
    nil
  end

  def request_headers(env)
    env.each_with_object({}) do |(key, value), headers|
      if key.start_with?('HTTP_')
        headers[key.delete_prefix('HTTP_').split('_').map(&:capitalize).join('-')] = value
      elsif %w[CONTENT_TYPE CONTENT_LENGTH].include?(key)
        headers[key.split('_').map(&:capitalize).join('-')] = value
      end
    end
  end

  def read_body(env)
    input = env['rack.input']
    return '' unless input

    env['rack.input'] = input = StringIO.new(input.read.to_s) unless input.respond_to?(:rewind)
    input.rewind
    data = input.read(WebhookAudits::Content::MAX_BODY_BYTES + 1).to_s
    input.rewind
    data
  end

  # Forms with files (e-mail, media) are kept as their parsed fields; files only by name, type and size.
  def record_form_params(delivery, env)
    return unless env['CONTENT_TYPE'].to_s.start_with?('multipart/') && delivery.request_data

    params = env['action_dispatch.request.request_parameters'] || env['rack.request.form_hash']
    return if params.blank?

    delivery.request_data['body'] = WebhookAudits::FormParams.body(params, content_type: env['CONTENT_TYPE'],
                                                                           size: env['CONTENT_LENGTH'].presence&.to_i)
  rescue StandardError => e
    Rails.logger.warn("Inbound webhook audit could not read the form (#{e.class.name})")
  end

  # Only bodies that Rack lets a middleware read (to_ary) are kept; a streamed body passes through untouched.
  def response_data(status, headers, body)
    data = { 'status' => status, 'headers' => WebhookAudits::Content.headers(headers) }
    return [body, data] unless body.respond_to?(:to_ary)

    parts = body.to_ary
    content_type = headers.to_h.find { |name, _| name.to_s.casecmp?('content-type') }&.last
    data['body'] = WebhookAudits::Content.body(parts.join, content_type: content_type, limit: WebhookAudits::Content::MAX_RESPONSE_BYTES)
    [parts, data]
  rescue StandardError => e
    Rails.logger.warn("Inbound webhook audit could not read the response (#{e.class.name})")
    [parts || body, data]
  end

  def webhook_provider(env)
    return unless env['REQUEST_METHOD'] == 'POST'

    path = env['PATH_INFO'].to_s.delete_suffix('/').delete_suffix('.json')
    return 'facebook' if path == '/bot'
    return 'integration' if path == '/api/v1/integrations/webhooks'
    return 'twilio' if TWILIO_PATH.match?(path)
    return 'email' if MAILBOX_PATH.match?(path)

    CHANNEL_PATH.match(path)&.[](1)
  end
end
