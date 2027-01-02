# The destination of a short link: how it is kept (`clean`) and which ones a link can open (`uri`).
module ShortLinks::Destination
  MAX_SIZE = 2_048
  SCHEME = %r{\A[a-z][a-z0-9+.-]*://}i
  # The name of a site (with a dot) or an IP address, in the characters every browser takes as they are.
  HOST = /\A(?:[a-z0-9_-]+(?:\.[a-z0-9_-]+)+|\[[0-9a-f:.]+\])\z/i
  # What gets encoded in each part of an address: what a browser does not send as it is, and a
  # percent sign that encodes nothing. An encoding that came (%2B, %C3%A7) stays byte by byte.
  LOOSE_PERCENT = /%(?![0-9A-Fa-f]{2})/
  ENCODED_IN = {
    path: %r{#{LOOSE_PERCENT}|[^A-Za-z0-9\-._~!$&'()*+,;=:@/%]},
    query: %r{#{LOOSE_PERCENT}|[^A-Za-z0-9\-._~!$&()*+,;=:@/?\[\]\\^{|}%]},
    fragment: %r{#{LOOSE_PERCENT}|[^A-Za-z0-9\-._~!$&'()*+,;=:@/?%]}
  }.freeze

  module_function

  # The address as a browser sends it: with https:// when none was typed, the name of the site in
  # small letters, accents and spaces encoded. What came already encoded is not touched: some sites
  # tell "%2B" from "+". What cannot be read stays as it came, for `uri` to refuse, and what is too
  # long is not read at all.
  def clean(text)
    text = text.to_s.scrub.strip
    return text if text.empty? || text.length > MAX_SIZE || text.match?(/[[:cntrl:]]/)

    text = "https://#{text}" unless text.match?(SCHEME)
    written(Addressable::URI.parse(text))
  rescue StandardError
    text
  end

  # The address read, when a link can open it: http or https, the name of a site or an IP address
  # (HOST), no user and password. Nothing otherwise.
  def uri(text)
    text = text.to_s
    return if text.match?(/[[:cntrl:][:space:]]/)

    uri = URI.parse(text)
    uri if uri.is_a?(URI::HTTP) && uri.userinfo.nil? && uri.host.to_s.match?(HOST)
  rescue URI::InvalidURIError
    nil
  end

  def written(uri)
    query = uri.query && "?#{encode(uri.query, :query)}"
    fragment = uri.fragment && "##{encode(uri.fragment, :fragment)}"
    "#{uri.normalized_site}#{encode(uri.path.presence || '/', :path)}#{query}#{fragment}"
  end

  def encode(text, part)
    text.gsub(ENCODED_IN.fetch(part)) { |char| char.bytes.map { |byte| format('%%%02X', byte) }.join }
  end
end
