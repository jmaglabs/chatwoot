# Ends an IMAP session for good. LOGOUT tells the provider that the session is over; net-imap
# keeps the socket open after it, so the socket is closed here as well.
module Imap::Connection
  # A server that answers takes a moment; one that stopped answering is not waited for.
  LOGOUT_TIMEOUT = 2

  module_function

  def close(imap)
    return if imap.nil?

    Timeout.timeout(LOGOUT_TIMEOUT) { imap.logout }
  rescue StandardError => e
    Rails.logger.info "[IMAP] Logout failed: #{e.class}"
  ensure
    drop(imap)
  end

  # Closes the socket without a word to the server.
  def drop(imap)
    imap&.disconnect
  rescue StandardError => e
    Rails.logger.info "[IMAP] Disconnect failed: #{e.class}"
  end
end
