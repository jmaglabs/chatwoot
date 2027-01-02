require 'net/imap'

# Short read-only IMAP session of an email inbox, for the folders the Webmail
# reads straight from the provider. Folders are opened with EXAMINE and emails
# read with BODY.PEEK, so nothing is marked, moved or deleted there.
#
# Every request signs in again, so the sessions of one inbox are limited (see
# Imap::ConnectionLimit) and each one ends with a LOGOUT.
class Webmail::Remote::Client
  OPEN_TIMEOUT = 5
  # With the LOGOUT, below the 15 seconds a web request may take (rack-timeout).
  SESSION_TIMEOUT = 12
  # A session counts for the inbox until it is closed, or for this long when nobody closes it.
  SLOT_SECONDS = 20
  # How long a request waits for a free session of the inbox, and how often it looks again.
  SLOT_WAIT = 3
  SLOT_RETRY = 0.25

  PROVIDER_ERRORS = [
    OAuth2::Error, Faraday::Error, Net::IMAP::Error, Timeout::Error, OpenSSL::SSL::SSLError, SystemCallError, SocketError, IOError
  ].freeze

  Mailbox = Struct.new(:uid_validity, :uid_next, :total)

  def self.open(inbox, &)
    new(inbox).open(&)
  end

  def initialize(inbox)
    @inbox = inbox
    @channel = inbox.channel
  end

  def open
    raise Webmail::Remote::Error, :remote_disabled unless @channel.imap_enabled?
    raise Webmail::Remote::Error, :remote_login_expired if @channel.reauthorization_required?

    Timeout.timeout(SESSION_TIMEOUT) do
      take_slot
      connect
      yield self
    end
  rescue *PROVIDER_ERRORS => e
    Rails.logger.warn "[Webmail::Remote] Inbox #{@inbox.id}: #{e.class}"
    raise Webmail::Remote::Error, error_key(e)
  ensure
    disconnect
  end

  def folders
    @imap.list('', '*').to_a
  end

  # { 'MESSAGES' => 10, 'UNSEEN' => 2 }, or nil when the provider refuses this folder.
  def counts(folder_name)
    @imap.status(folder_name, %w[MESSAGES UNSEEN])
  rescue Net::IMAP::NoResponseError, Net::IMAP::BadResponseError
    nil
  end

  def examine(folder_name)
    @imap.examine(folder_name)
    Mailbox.new(last_response('UIDVALIDITY'), last_response('UIDNEXT'), last_response('EXISTS').to_i)
  rescue Net::IMAP::NoResponseError
    raise Webmail::Remote::Error, :remote_folder_missing
  end

  def fetch(sequence, attributes)
    @imap.fetch(sequence, attributes).to_a
  end

  def uid_fetch(uids, attributes)
    @imap.uid_fetch(uids, attributes).to_a
  end

  # The criteria go as a list, so the library quotes what the person typed.
  def uid_search(criteria, charset = nil)
    @imap.uid_search(criteria, charset).to_a
  end

  private

  def take_slot
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + SLOT_WAIT
    until (@slot = connection_limit.take_for_webmail(SLOT_SECONDS))
      raise Webmail::Remote::Error, :remote_busy if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline

      sleep SLOT_RETRY
    end
  end

  def connection_limit
    @connection_limit ||= Imap::ConnectionLimit.new(@inbox)
  end

  # A token the provider did not renew asks for a new connection of the account. A sign in the
  # mail server refused may be a passing refusal, so nobody is told that the login expired.
  def error_key(error)
    return :remote_login_expired if error.is_a?(OAuth2::Error)

    Webmail::SyncStatus.reason_for(error) == 'auth' ? :remote_login_refused : :remote_unavailable
  end

  def connect
    mechanism, password = credentials
    @imap = SafeMailServer::ImapClient.new(@channel.imap_address, port: @channel.imap_port, ssl: @channel.imap_enable_ssl, open_timeout: OPEN_TIMEOUT)
    Imap::Authentication.authenticate!(@imap, mechanism, @channel.imap_login, password)
  end

  def credentials
    return ['XOAUTH2', access_token(Google::RefreshOauthTokenService)] if @channel.google?
    return ['XOAUTH2', access_token(Microsoft::RefreshOauthTokenService)] if @channel.microsoft?

    [@channel.imap_authentication, @channel.imap_password]
  end

  # The token services raise a plain RuntimeError when there is no way to renew it.
  def access_token(service)
    service.new(channel: @channel).access_token
  rescue RuntimeError
    raise Webmail::Remote::Error, :remote_login_expired
  end

  def last_response(type)
    @imap.responses(type).last
  end

  def disconnect
    Imap::Connection.close(@imap)
    connection_limit.release(@slot)
  end
end
