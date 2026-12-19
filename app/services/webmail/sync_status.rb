require 'net/imap'

# Last IMAP sync of an email inbox, written by Inboxes::FetchImapEmailsJob and
# shown under the mailbox list. Kept in Redis (no migration): it is a status,
# not a record. Failures keep only a reason code; the server's own message can
# hold addresses or other details and never reaches the browser.
class Webmail::SyncStatus
  KEY = 'WEBMAIL::SYNC_STATUS::%<inbox_id>d'.freeze
  TTL = 30.days.to_i

  AUTH_PATTERN = Regexp.union(
    /AUTHENTICATIONFAILED/i, /AUTHENTICATE failed/i, /LOGIN failed/i, /Invalid credentials/i,
    /authentication failed/i, /password/i, /senha/i
  )

  REASONS = %w[auth reauthorization connection timeout ssl server unknown].freeze

  # First match wins: ByeResponseError is also a Net::IMAP::Error.
  ERROR_REASONS = [
    [[OpenSSL::SSL::SSLError], 'ssl'],
    [[Timeout::Error, Net::ReadTimeout], 'timeout'],
    [[Errno::ECONNREFUSED, Errno::ECONNRESET, Errno::ENETUNREACH, Errno::EHOSTUNREACH, SocketError,
      Net::IMAP::ByeResponseError, IOError], 'connection'],
    [[Net::IMAP::Error], 'server']
  ].freeze

  class << self
    def record_success(inbox)
      write(inbox, read(inbox).merge('last_success_at' => Time.current.to_i, 'last_error_at' => nil, 'error' => nil))
    end

    def record_failure(inbox, reason)
      reason = REASONS.include?(reason.to_s) ? reason.to_s : 'unknown'
      write(inbox, read(inbox).merge('last_error_at' => Time.current.to_i, 'error' => reason))
    end

    # { last_success_at:, last_error_at:, error: } with unix seconds; the error
    # is set only when the last attempt failed.
    def for(inbox)
      data = read(inbox)
      {
        last_success_at: data['last_success_at'],
        last_error_at: data['error'] ? data['last_error_at'] : nil,
        error: data['error']
      }
    end

    # Called when the inbox is deleted, so no sync status outlives it.
    def clear(inbox)
      Redis::Alfred.delete(key(inbox))
    rescue StandardError
      nil
    end

    def reason_for(error)
      return 'auth' if error.is_a?(OAuth2::Error)
      return no_response_reason(error) if error.is_a?(Net::IMAP::NoResponseError)

      match = ERROR_REASONS.find { |classes, _reason| classes.any? { |klass| error.is_a?(klass) } }
      match ? match.last : 'unknown'
    end

    private

    # The server says NO both to a wrong password and to other requests.
    def no_response_reason(error)
      AUTH_PATTERN.match?(error.message.to_s) ? 'auth' : 'server'
    end

    def key(inbox)
      format(KEY, inbox_id: inbox.id)
    end

    def read(inbox)
      raw = Redis::Alfred.get(key(inbox))
      raw.present? ? JSON.parse(raw) : {}
    rescue StandardError
      {}
    end

    # The status must never break a sync or a page.
    def write(inbox, data)
      Redis::Alfred.set(key(inbox), data.to_json, ex: TTL)
    rescue StandardError => e
      Rails.logger.warn "[Webmail::SyncStatus] Could not save the sync status of inbox #{inbox.id}: #{e.class}"
    end
  end
end
