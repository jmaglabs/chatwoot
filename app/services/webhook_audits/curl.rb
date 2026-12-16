# A cURL command that repeats an audited request. Filtered headers, transport headers and binary or cut bodies are left out.
module WebhookAudits::Curl
  HIDDEN_HEADERS = %w[host content-length connection accept-encoding version transfer-encoding].freeze

  def self.build(method:, url:, headers:, body:)
    parts = ["curl -X #{method.to_s.upcase} #{shell_quote(url)}"]
    headers.to_h.each do |name, value|
      next if hidden?(name, value)

      parts << "-H #{shell_quote("#{name}: #{value}")}"
    end
    text = body.to_h['text']
    parts << "--data-raw #{shell_quote(text)}" if text.present? && !body['truncated']
    parts.join(" \\\n  ")
  end

  def self.hidden?(name, value)
    name = name.to_s.downcase
    value == WebhookAudits::Content::FILTERED || HIDDEN_HEADERS.include?(name) || name.start_with?('x-forwarded-')
  end

  def self.shell_quote(value)
    "'#{value.to_s.gsub("'", "'\\\\''")}'"
  end
end
