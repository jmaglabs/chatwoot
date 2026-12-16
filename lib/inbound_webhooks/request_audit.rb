class InboundWebhooks::RequestAudit
  CHANNELS = %w[twitter line telegram sms whatsapp waha instagram tiktok shopify stripe_app stripe firecrawl].freeze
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

    delivery = InboundWebhooks::Audit.receive(provider)
    return @app.call(env) unless delivery

    with_delivery(delivery, env)
  end

  private

  def with_delivery(delivery, env)
    previous_id = ActiveSupport::IsolatedExecutionState[:inbound_webhook_delivery_id]
    ActiveSupport::IsolatedExecutionState[:inbound_webhook_delivery_id] = delivery.id
    response = @app.call(env)
    InboundWebhooks::Audit.respond(delivery, response.first)
    response
  rescue StandardError => e
    status = ActionDispatch::ExceptionWrapper.status_code_for_exception(e.class.name)
    InboundWebhooks::Audit.respond(delivery, status, e)
    raise
  ensure
    ActiveSupport::IsolatedExecutionState[:inbound_webhook_delivery_id] = previous_id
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
