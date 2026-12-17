# Rules for the customer's endpoint URL. Used when the settings are saved and again
# before every request and every redirect, so a URL that was fine yesterday cannot be
# turned into a request to the server's own network today.
#
# DNS answers are checked at request time by SsrfFilter (see Client); this class only
# looks at the URL text.
class Integrations::ExternalContactLookup::EndpointPolicy
  MAX_URL_LENGTH = 2048
  DEFAULT_ALLOWED_PORTS = [443, 8443].freeze
  # Cloud metadata and other names that only make sense inside the server's network.
  BLOCKED_HOSTNAMES = %w[
    localhost
    metadata
    metadata.google.internal
    metadata.goog
    instance-data
    instance-data.ec2.internal
    metadata.azure.com
    metadata.platformequinix.com
  ].freeze
  BLOCKED_SUFFIXES = %w[.localhost .local .internal .localdomain .home.arpa .lan .intranet .corp].freeze

  class << self
    # Returns nil when the URL is allowed, or an error code (symbol) when it is not.
    def violation(url)
      uri = parse(url)
      return :invalid if uri.nil?

      scheme_violation(uri) || host_violation(uri) || port_violation(uri)
    end

    def allowed?(url)
      violation(url).nil?
    end

    def allowed_schemes
      insecure_allowed? ? %w[https http] : %w[https]
    end

    def blocked_hostname?(hostname)
      host = hostname.to_s.downcase.delete_suffix('.')
      return true if host.blank?
      return true if BLOCKED_HOSTNAMES.include?(host)

      BLOCKED_SUFFIXES.any? { |suffix| host.end_with?(suffix) }
    end

    private

    def parse(url)
      return if url.blank? || url.to_s.length > MAX_URL_LENGTH

      uri = URI.parse(url.to_s.strip)
      return unless uri.is_a?(URI::HTTP) && uri.host.present?

      uri
    rescue URI::InvalidURIError
      nil
    end

    def scheme_violation(uri)
      return :https_required unless allowed_schemes.include?(uri.scheme)
      return :credentials_in_url if uri.userinfo.present?

      nil
    end

    def host_violation(uri)
      return :internal_address if blocked_hostname?(uri.hostname)

      ip = ip_literal(uri.hostname)
      return :internal_address if ip && unsafe_ip?(ip)

      nil
    end

    def port_violation(uri)
      return if insecure_allowed?
      return if allowed_ports.include?(uri.port)

      :port_not_allowed
    end

    def ip_literal(hostname)
      IPAddr.new(hostname.to_s.delete_prefix('[').delete_suffix(']'))
    rescue IPAddr::InvalidAddressError
      nil
    end

    # The same list SsrfFilter uses after DNS: loopback, private, link-local
    # (169.254.169.254), CGNAT, IPv6 local and the rest.
    def unsafe_ip?(ip)
      SsrfFilter.send(:unsafe_ip_address?, ip)
    end

    def allowed_ports
      ports = ENV.fetch('EXTERNAL_CONTACT_LOOKUP_ALLOWED_PORTS', '').split(',').map(&:strip).filter_map do |port|
        Integer(port, exception: false)
      end
      ports.presence || DEFAULT_ALLOWED_PORTS
    end

    # Plain http and any port only on a developer machine. The test suite runs with the
    # production rules.
    def insecure_allowed?
      Rails.env.development?
    end
  end
end
