module SuperAdmin::WebhookAuditsHelper
  JSON_TOKEN = /(&quot;(?:\\.|[^&\\]|&(?!quot;))*&quot;)(\s*:)?|\b(true|false|null)\b|(-?\b\d+(?:\.\d+)?(?:[eE][+-]?\d+)?\b)/

  # The body as text for the page and the Copiar button: JSON comes indented.
  def webhook_body_text(body)
    text = body.to_h['text'].to_s
    return text if body['truncated']

    JSON.pretty_generate(JSON.parse(text))
  rescue JSON::ParserError
    text
  end

  # Colors keys, strings, numbers and literals of an indented JSON. The text is escaped first.
  def highlighted_json(text)
    ERB::Util.html_escape(text).gsub(JSON_TOKEN) do
      string, colon, literal, number = Regexp.last_match.captures
      if string
        css = colon ? 'text-n-blue-11' : 'text-n-teal-11'
        "<span class=\"#{css}\">#{string}</span>#{colon}"
      elsif literal
        "<span class=\"text-n-ruby-11\">#{literal}</span>"
      else
        "<span class=\"text-n-amber-11\">#{number}</span>"
      end
    end.html_safe # rubocop:disable Rails/OutputSafety
  end

  def webhook_curl(request)
    WebhookAudits::Curl.build(method: request['method'], url: request['url'], headers: request['headers'], body: request['body'].to_h)
  end

  def webhook_audit_status(delivery)
    if delivery.is_a?(OutboundWebhookDelivery)
      return [t("super_admin.webhook_audits.outbound.states.#{delivery.state}"),
              outbound_tone(delivery.state)]
    end

    status = delivery.audit_status
    [t("super_admin.webhook_audits.states.#{status}"), { failed: :danger, rejected: :danger, processed: :success }.fetch(status, :neutral)]
  end

  # A plain sentence for a refused or ignored webhook, the class name for a failure.
  def webhook_audit_reason(delivery)
    reason = delivery.audit_reason
    return t("super_admin.webhook_audits.reasons.#{reason}") if reason

    delivery.audit_error_type || '—'
  end

  private

  def outbound_tone(state)
    { 'delivered' => :success, 'failed' => :danger }.fetch(state, :warning)
  end
end
