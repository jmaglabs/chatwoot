require 'net/imap'

class Inboxes::FetchImapEmailsJob < MutexApplicationJob
  queue_as :scheduled_jobs

  def perform(channel, interval = 1)
    Rails.logger.info "[IMAP::FETCH_EMAIL_SERVICE] Job started for inbox #{channel.inbox.id}"

    return log_skipped_fetch(channel) unless should_fetch_email?(channel)
    return if waiting_after_failures?(channel)

    fetch_mails_with_lock(channel, interval)
  rescue *ExceptionList::IMAP_EXCEPTIONS => e
    Rails.logger.error "Authorization error for email channel - #{channel.inbox.id} : #{e.message}"
    record_sync_failure(channel, e)
  rescue IOError, OpenSSL::SSL::SSLError, Timeout::Error, Net::IMAP::NoResponseError, Net::IMAP::BadResponseError,
         Net::IMAP::InvalidResponseError, Net::IMAP::ResponseParseError, Net::IMAP::ResponseReadError, Net::IMAP::ResponseTooLargeError => e
    Rails.logger.error "Error for email channel - #{channel.inbox.id} : #{e.message}"
    record_sync_failure(channel, e)
  rescue LockAcquisitionError
    Rails.logger.error "Lock failed for #{channel.inbox.id}"
  rescue StandardError => e
    handle_unexpected_error(e, channel)
  end

  private

  # A job queued before the inbox was deleted has nothing to fetch any more.
  def should_fetch_email?(channel)
    !Inbox.gone_or_pending_deletion?(channel.inbox.id) && channel.imap_enabled? && !channel.reauthorization_required?
  end

  def handle_unexpected_error(error, channel)
    Rails.logger.error "[IMAP::FETCH_EMAIL_SERVICE] Unexpected error for inbox #{channel.inbox.id} : #{error.class} - #{error.message}"
    ChatwootExceptionTracker.new(error, account: channel.account).capture_exception
    record_sync_failure(channel, error)
  end

  def fetch_mails_with_lock(channel, interval)
    inbox_id = channel.inbox.id
    key = format(::Redis::Alfred::EMAIL_MESSAGE_MUTEX, inbox_id: inbox_id)
    success = false
    started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    Rails.logger.info "[IMAP::FETCH_EMAIL_SERVICE] Attempting lock for inbox #{inbox_id}"
    with_lock(key, 5.minutes) do
      Rails.logger.info "[IMAP::FETCH_EMAIL_SERVICE] Lock acquired for inbox #{inbox_id}"
      success = process_email_for_channel(channel, interval)
    end

    duration = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at).round(1)
    # Deleted while fetching: leave no sync status behind for it.
    return log_deleted_inbox(channel) if Inbox.gone_or_pending_deletion?(inbox_id)

    if success
      Rails.logger.info "[IMAP::FETCH_EMAIL_SERVICE] Job completed for inbox #{inbox_id} in #{duration}s"
      Webmail::SyncStatus.record_success(channel.inbox)
      # The authorization works: the errors counted before were passing ones.
      channel.clear_authorization_errors
    else
      Rails.logger.error "[IMAP::FETCH_EMAIL_SERVICE] Job completed with authorization error for inbox #{inbox_id} in #{duration}s"
      # The mail server was not reached: the count of authorization errors decides when to ask for a new sign in.
      Webmail::SyncStatus.record_failure(channel.inbox, 'auth', wait: false)
    end
  end

  # After failed attempts the provider is left alone for a while: see Webmail::SyncStatus.
  def waiting_after_failures?(channel)
    return false unless Webmail::SyncStatus.backing_off?(channel.inbox)

    Rails.logger.info "[IMAP::FETCH_EMAIL_SERVICE] Skipping fetch for #{channel.inbox.id} : waiting after failed attempts"
    true
  end

  def log_deleted_inbox(channel)
    Rails.logger.info "[IMAP::FETCH_EMAIL_SERVICE] Skipping fetch for #{channel.inbox.id} : inbox deleted"
  end

  def log_skipped_fetch(channel)
    return log_deleted_inbox(channel) if Inbox.gone_or_pending_deletion?(channel.inbox.id)

    Rails.logger.info "[IMAP::FETCH_EMAIL_SERVICE] Skipping fetch for #{channel.inbox.id} : " \
                      "imap_enabled: #{channel.imap_enabled?}, reauthorization_required: #{channel.reauthorization_required?}"
    # A channel waiting for a new login has not synced; the mailbox says why.
    Webmail::SyncStatus.record_failure(channel.inbox, 'reauthorization') if channel.imap_enabled? && channel.reauthorization_required?
  end

  def record_sync_failure(channel, error)
    return if Inbox.gone_or_pending_deletion?(channel.inbox.id)

    Webmail::SyncStatus.record_failure(channel.inbox, Webmail::SyncStatus.reason_for(error))
  end

  def process_email_for_channel(channel, interval)
    inbound_emails = if channel.microsoft?
                       Imap::MicrosoftFetchEmailService.new(channel: channel, interval: interval).perform
                     elsif channel.google?
                       Imap::GoogleFetchEmailService.new(channel: channel, interval: interval).perform
                     else
                       Imap::FetchEmailService.new(channel: channel, interval: interval).perform
                     end

    Rails.logger.info "[IMAP::FETCH_EMAIL_SERVICE] Fetched #{inbound_emails.length} new emails for inbox #{channel.inbox.id}"

    process_mails(inbound_emails, channel)

    Rails.logger.info "[IMAP::FETCH_EMAIL_SERVICE] Finished processing fetched emails for inbox #{channel.inbox.id}"
    true
  rescue OAuth2::Error => e
    Rails.logger.error "[IMAP::FETCH_EMAIL_SERVICE] OAuth error for inbox #{channel.inbox.id} : #{e.message}"
    channel.authorization_error!
    false
  end

  def process_mails(inbound_emails, channel)
    inbound_emails.each do |inbound_mail|
      # The inbox can be deleted while a long batch runs: stop saving its emails.
      break if Inbox.gone_or_pending_deletion?(channel.inbox.id)

      process_mail(inbound_mail, channel)
    end
  end

  def should_skip_email?(message_id)
    failure_count = Rails.cache.read("email_failures:#{message_id}") || 0
    failure_count >= 3
  end

  def mark_email_as_failed(message_id)
    failure_count = Rails.cache.read("email_failures:#{message_id}") || 0
    Rails.cache.write("email_failures:#{message_id}", failure_count + 1, expires_in: 6.hours)
  end

  def process_mail(inbound_mail, channel)
    # Skip if this email has failed multiple times recently
    if should_skip_email?(inbound_mail.message_id)
      Rails.logger.warn "[IMAP] Skipping problematic email: #{inbound_mail.message_id}"
      return
    end

    begin
      Timeout.timeout(email_processing_timeout) do
        Imap::ImapMailbox.new.process(inbound_mail, channel)
      end
    rescue Timeout::Error
      mark_email_as_failed(inbound_mail.message_id)
      Rails.logger.error "[IMAP] Email processing timeout (#{email_processing_timeout}s): #{inbound_mail.message_id}"
    rescue StandardError => e
      mark_email_as_failed(inbound_mail.message_id)
      Rails.logger.error "[IMAP] Failed to process email #{inbound_mail.message_id}: #{e.message}"
      ChatwootExceptionTracker.new(e, account: channel.account).capture_exception
    end
  end

  def email_processing_timeout
    GlobalConfigService.load('EMAIL_PROCESSING_TIMEOUT_SECONDS', 60).to_i
  end
end
