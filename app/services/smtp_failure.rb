# Turns the error of an email delivery into a short code, which each page explains in its own words.
module SmtpFailure
  # Checked in this order: the first match wins.
  REASONS = {
    address_not_allowed: [SafeMailServer::DisallowedAddressError],
    server_not_found: [SocketError],
    connection_dropped: [Errno::ECONNRESET, Errno::EPIPE, EOFError],
    timeout: [Timeout::Error, Errno::ETIMEDOUT],
    connection_refused: [SystemCallError],
    invalid_settings: [ArgumentError]
  }.freeze

  class << self
    def reason(error)
      return error.message.match?(/certificate|hostname/i) ? :certificate : :wrong_security if error.is_a?(OpenSSL::SSL::SSLError)

      REASONS.find { |_reason, classes| classes.any? { |error_class| error.is_a?(error_class) } }&.first || protocol_reason(error)
    end

    # Only the numbers of the answer, such as "550 5.1.1": the text may repeat the credentials.
    def server_code(error)
      return unless error.is_a?(Net::ProtocolError)

      error.message.to_s.scrub('').match(/\A(\d{3})(?:[ -](\d\.\d{1,3}\.\d{1,3}))?(?!\S)/)&.captures&.compact&.join(' ')
    end

    private

    def protocol_reason(error)
      case error
      when Net::SMTPUnsupportedCommand then :starttls_unsupported
      when Net::SMTPAuthenticationError then error.message.match?(/starttls|encryption required/i) ? :wrong_security : :login_refused
      when Net::ProtocolError then :message_refused
      else :unexpected
      end
    end
  end
end
