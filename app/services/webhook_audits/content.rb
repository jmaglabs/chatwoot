# Prepares the raw content of a webhook for the Super Admin audit.
# Secrets are always replaced with FILTERED before anything is saved, and bodies are cut at MAX_BODY_BYTES.
module WebhookAudits::Content
  FILTERED = '[FILTRADO]'.freeze
  MAX_BODY_BYTES = 256.kilobytes
  MAX_RESPONSE_BYTES = 16.kilobytes
  MAX_ERROR_LENGTH = 500

  SENSITIVE_HEADER = /authorization|cookie|api[-_]?key|signature|hmac|token|secret|password|\Ax-waha-|\Ax-hub-/i
  SENSITIVE_KEYS = [
    /passw(?:or)?d/i, /secret/i, /token/i, /api[-_.]?key/i, /apikey/i, /access[-_.]?key/i, /private[-_.]?key/i,
    /signature/i, /hmac/i, /\Aauthorization\z/i, /cookie/i, /\Aotp/i, /credential/i
  ].freeze
  # Query strings also carry short names for keys and signatures (?key=, ?sig=).
  SENSITIVE_QUERY_KEYS = (SENSITIVE_KEYS + [/\A(?:key|sig|code)\z/i]).freeze
  URL_IN_TEXT = %r{https?://[^\s"'<>]+}
  SENSITIVE_TEXT_KEY = /[\w.-]*(?:passw(?:or)?d|secret|token|api[-_.]?key|apikey|signature|hmac|authorization)[\w.-]*/i
  # key=value, key: value, "key": "value" and Authorization-style "Bearer xyz" inside plain text.
  TEXT_SECRET = /(#{SENSITIVE_TEXT_KEY.source}["']?\s*[:=]\s*["']?)(?:Bearer\s+|Basic\s+)?[^"'&\s,;<>}\]]+/i
  # Path segments that are credentials themselves.
  SECRET_PATHS = %r{\A(/webhooks/(?:telegram|waha|whatsapp_qr/[a-z]+))/[^/?]+}
  TEXT_TYPES = %r{\A(?:text/|application/(?:[\w.+-]*\+)?(?:json|xml|javascript|graphql|x-www-form-urlencoded|x-ndjson))}i

  class << self
    def headers(raw)
      raw.to_h.each_with_object({}) do |(name, value), result|
        name = name.to_s
        result[name] = SENSITIVE_HEADER.match?(name) ? FILTERED : Array(value).join(', ').first(4096)
      end
    end

    # Masks the userinfo, secret path segments and secret query parameters.
    def url(raw)
      text(raw.to_s.strip).first(4096)
    end

    def path(raw_path, raw_query = nil)
      result = raw_path.to_s.sub(SECRET_PATHS, "\\1/#{FILTERED}")
      raw_query.present? ? "#{result}?#{query(raw_query)}" : result
    end

    def query(raw)
      URI.encode_www_form(Rack::Utils.parse_query(raw.to_s).map { |key, value| [key, sensitive_query?(key) ? FILTERED : value] })
         .gsub(CGI.escape(FILTERED), FILTERED)
    rescue ArgumentError, Rack::Utils::ParameterTypeError
      text(raw)
    end

    # Returns { content_type, size, truncated, binary, text }. Binary or media bodies keep only their size and type.
    def body(raw, content_type: nil, size: nil, limit: MAX_BODY_BYTES)
      raw = raw.to_s.dup.force_encoding(Encoding::UTF_8)
      size ||= raw.bytesize
      details = { 'content_type' => content_type.presence, 'size' => size }.compact
      return details.merge('binary' => true) unless text_body?(raw, content_type)

      masked = masked_text(raw, content_type)
      truncated = size > limit || masked.bytesize > limit
      details.merge('text' => masked.byteslice(0, limit).scrub(''), 'truncated' => truncated)
    end

    def error(error)
      return if error.blank?

      { 'class' => error.class.name, 'message' => text(error.message.to_s).first(MAX_ERROR_LENGTH) }
    end

    def text(raw)
      raw.to_s.gsub(TEXT_SECRET) { "#{Regexp.last_match(1)}#{FILTERED}" }.gsub(URL_IN_TEXT) { |found| url_in_text(found) }
    end

    def filter(data)
      parameter_filter.filter(data.is_a?(Hash) ? data : { '_' => data }).then { |result| data.is_a?(Hash) ? result : result['_'] }
    end

    private

    def url_in_text(found)
      uri = URI.parse(found)
      return found if uri.host.blank?

      port = ":#{uri.port}" if uri.port && uri.port != uri.default_port
      "#{uri.scheme}://#{'FILTRADO@' if uri.userinfo.present?}#{uri.host}#{port}#{path(uri.path, uri.query)}"
    rescue URI::Error
      found
    end

    def parameter_filter
      @parameter_filter ||= ActiveSupport::ParameterFilter.new(SENSITIVE_KEYS, mask: FILTERED)
    end

    def sensitive_query?(key)
      SENSITIVE_QUERY_KEYS.any? { |pattern| pattern.match?(key.to_s) }
    end

    def text_body?(raw, content_type)
      type = content_type.to_s
      return false if type.start_with?('multipart/')
      return false if type.present? && !TEXT_TYPES.match?(type)

      raw.valid_encoding? && raw.exclude?("\u0000")
    end

    def masked_text(raw, content_type)
      if content_type.to_s.include?('json') || raw.lstrip.start_with?('{', '[')
        json_text(raw)
      elsif content_type.to_s.include?('urlencoded')
        query(raw)
      else
        text(raw)
      end
    end

    def json_text(raw)
      JSON.generate(filter(JSON.parse(raw)))
    rescue JSON::ParserError
      text(raw)
    end
  end
end
