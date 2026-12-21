# Opens a short Google Maps link (the one phones share) and returns the full link
# it points to. Only the hosts below are ever contacted and redirects are not
# followed: the answer is just the address in the redirect, checked to be Google.
class SharedAttachments::MapLink
  SHORT_HOSTS = %w[maps.app.goo.gl goo.gl].freeze
  GOOGLE_HOST = /\A(www\.|maps\.)?google\.(com|[a-z]{2}|com?\.[a-z]{2})\z/
  MAX_HOPS = 3
  TIMEOUT = 5
  NETWORK_ERRORS = [HTTParty::Error, SocketError, Timeout::Error, OpenSSL::SSL::SSLError, SystemCallError].freeze

  def self.short?(url)
    uri = parse(url)
    uri.present? && SHORT_HOSTS.include?(uri.host)
  end

  # nil when it is not a web address on the standard port, or it carries a login.
  def self.parse(url)
    uri = URI.parse(url.to_s.strip)
    return unless uri.is_a?(URI::HTTPS) && uri.userinfo.nil? && uri.port == 443

    uri
  rescue URI::InvalidURIError
    nil
  end

  def initialize(url)
    @url = url
  end

  # Full Google Maps link, or nil.
  def resolve
    url = @url
    MAX_HOPS.times do
      return unless self.class.short?(url)

      url = redirect_of(self.class.parse(url))
      return url if self.class.parse(url)&.host&.match?(GOOGLE_HOST)
    end
    nil
  rescue *NETWORK_ERRORS => e
    Rails.logger.warn("[SharedAttachments::MapLink] #{e.class}")
    nil
  end

  private

  def redirect_of(uri)
    HTTParty.get(uri.to_s, follow_redirects: false, timeout: TIMEOUT).headers['location']
  end
end
