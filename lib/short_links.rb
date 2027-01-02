require 'uri'

# Short links: whoever installs the product points an address of their own to it and tells which
# in SHORT_LINKS_DOMAIN (a domain, optionally with http:// or https:// and a port). One address for
# the whole installation, shared by every account. Without it there are no short links: the system
# does not show and its API refuses.
#
# That address serves the links and nothing else (ShortLinks::HostGate). It cannot be the address of
# the panel (FRONTEND_URL) nor of the help center (HELPCENTER_URL), which would stop opening: the
# variable is ignored then.
module ShortLinks
  ENV_KEY = 'SHORT_LINKS_DOMAIN'.freeze
  OWN_ADDRESSES = %w[FRONTEND_URL HELPCENTER_URL].freeze
  LABEL = '[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?'.freeze
  HOST = /\A(?=.{1,253}\z)#{LABEL}(?:\.#{LABEL})*\z/
  DEFAULT_PORTS = { 'http' => 80, 'https' => 443 }.freeze

  Address = Struct.new(:scheme, :host, :port) do
    def base_url
      DEFAULT_PORTS[scheme] == port ? "#{scheme}://#{host}" : "#{scheme}://#{host}:#{port}"
    end
  end

  module_function

  # The address of the links, or nil when there is none. Read again only when the variables change.
  def address
    key = [ENV.fetch(ENV_KEY, nil), *OWN_ADDRESSES.map { |name| ENV.fetch(name, nil) }]
    memo = @memo
    return memo.last if memo && memo.first == key

    value = read(key.first, key.drop(1))
    @memo = [key, value].freeze
    value
  end

  def enabled?
    !address.nil?
  end

  def host
    address&.host
  end

  def base_url
    address&.base_url
  end

  def url_for(slug)
    "#{base_url}/#{slug}" if enabled?
  end

  # `name` as it comes in a request: any case, with or without a port.
  def host?(name)
    links = host
    !links.nil? && host_name(name) == links
  end

  def host_name(name)
    name.to_s.strip.downcase.sub(/:\d*\z/, '').chomp('.')
  end

  def parse(raw)
    text = raw.to_s.strip
    return if text.empty?

    uri = URI.parse(text.include?('://') ? text : "https://#{text}")
    host = host_name(uri.host)
    Address.new(uri.scheme, host, uri.port) if DEFAULT_PORTS.key?(uri.scheme) && host.match?(HOST) && bare?(uri)
  rescue URI::InvalidURIError
    nil
  end

  # Only the address: no user, no path, nothing after it.
  def bare?(uri)
    uri.userinfo.nil? && uri.query.nil? && uri.fragment.nil? && ['', '/'].include?(uri.path.to_s)
  end

  def read(raw, own_addresses)
    return if raw.to_s.strip.empty?

    address = parse(raw)
    return ignored('is not a valid address') if address.nil?
    return ignored('is the address of the panel or of the help center') if own_addresses.any? { |url| own_host(url) == address.host }

    address
  end

  # The host of an address of the product, also when it was written without http:// or https://.
  def own_host(url)
    text = url.to_s.strip
    host_name(URI.parse(text.include?('://') ? text : "https://#{text}").host)
  rescue URI::InvalidURIError
    nil
  end

  def ignored(reason)
    Rails.logger&.warn("#{ENV_KEY} #{reason}: short links are off.") if defined?(Rails)
    nil
  end
end
