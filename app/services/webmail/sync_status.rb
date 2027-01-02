require 'net/imap'

# Last IMAP sync of an email inbox, written by Inboxes::FetchImapEmailsJob and
# shown under the mailbox list. Kept in Redis (no migration): it is a status,
# not a record. Failures keep only a reason code; the server's own message can
# hold addresses or other details and never reaches the browser.
#
# It also spaces out the fetches of an inbox that is failing, so that a provider
# refusing the account is not asked to sign it in again every minute.
class Webmail::SyncStatus
  KEY = 'WEBMAIL::SYNC_STATUS::%<inbox_id>d'.freeze
  TTL = 30.days.to_i

  # Minutes to wait after 1, 2, 3, 4 and 5 or more failures in a row.
  RETRY_AFTER_MINUTES = [2, 4, 8, 15, 30].freeze
  # The last minutes of the day have no wait. The first fetch that works reads the emails
  # dated from the day before, and a wait that ended after midnight would move that date a
  # day forward, past emails that the fetch of every minute would have read.
  DAY_END_WITHOUT_WAIT = 5.minutes
  # Failures in a row that make the problem show to the administrators. Providers refuse a
  # sign in now and then, so one or two are not news.
  PERSISTENT_AFTER = 3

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
      change(inbox) do |data|
        data.merge('last_success_at' => Time.current.to_i, 'last_error_at' => nil, 'error' => nil,
                   'failures' => nil, 'failing_since' => nil, 'next_attempt_at' => nil)
      end
    end

    # `wait: false` is for a failure that never reached the mail server, such as a token the
    # provider did not renew. A channel that waits for a new sign in has not tried at all.
    def record_failure(inbox, reason, wait: true)
      reason = REASONS.include?(reason.to_s) ? reason.to_s : 'unknown'
      change(inbox) do |data|
        now = Time.current.to_i
        data = data.merge('last_error_at' => now, 'error' => reason, 'failing_since' => data['failing_since'] || now)
        next data if reason == 'reauthorization'

        failures = data['failures'].to_i + 1
        data.merge('failures' => failures, 'next_attempt_at' => (next_attempt_at(failures) if wait))
      end
    end

    # True while the fetch leaves the provider alone after failed attempts.
    def backing_off?(inbox)
      read(inbox)['next_attempt_at'].to_i > Time.current.to_i
    end

    # The connection settings changed: the next fetch tries them without waiting.
    def retry_now(inbox)
      change(inbox) { |data| data.except('next_attempt_at') }
    end

    # Unix seconds. The error comes only for a problem worth showing (see visible_error),
    # with the time the failures started and the time of the next attempt, when there is a wait.
    def for(inbox)
      data = read(inbox)
      error = visible_error(data)
      {
        last_success_at: data['last_success_at'],
        last_error_at: (data['last_error_at'] if error),
        error: error,
        failing_since: (data['failing_since'] if error),
        next_attempt_at: (data['next_attempt_at'] if error)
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

    # Code of the problem the administrators see: a channel that waits for a new sign in, an
    # inbox that never synced, or failures that keep coming.
    def visible_error(data)
      error = data['error']
      return if error.blank?

      error if error == 'reauthorization' || data['last_success_at'].blank? || data['failures'].to_i >= PERSISTENT_AFTER
    end

    # Whole minute, as the fetch is queued every minute.
    def next_attempt_at(failures)
      now = Time.current
      day_end = now.tomorrow.beginning_of_day - DAY_END_WITHOUT_WAIT
      return if now >= day_end

      wait = RETRY_AFTER_MINUTES[[failures, RETRY_AFTER_MINUTES.size].min - 1].minutes
      [(now + wait).beginning_of_minute, day_end].min.to_i
    end

    # Saves what the block makes of the status. When the problem shown to the administrators
    # changes, the inbox list kept by the browsers is refreshed.
    def change(inbox)
      before = read(inbox)
      after = yield(before)
      return if after == before

      write(inbox, after)
      inbox.update_account_cache if visible_error(after) != visible_error(before)
    rescue StandardError => e
      Rails.logger.warn "[Webmail::SyncStatus] Could not update the sync status of inbox #{inbox.id}: #{e.class}"
    end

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
