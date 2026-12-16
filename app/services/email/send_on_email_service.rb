class Email::SendOnEmailService < Base::SendOnChannelService
  # Saved on the message when no SMTP server can send it: the inbox has no SMTP
  # of its own and the server has no default one, so the mailer sends nothing.
  # The Webmail reads this text to explain the failure, so keep it stable.
  SMTP_NOT_CONFIGURED_ERROR = 'SMTP is not configured for this inbox.'.freeze
  # Saved when the mailer swallowed an SMTP error (ApplicationMailer rescues
  # ExceptionList::SMTP_EXCEPTIONS) and only logged it.
  SMTP_REFUSED_ERROR = 'The SMTP server refused the message (see the server logs).'.freeze
  MAX_ERROR_LENGTH = 500

  private

  def channel_class
    Channel::Email
  end

  def perform_reply
    return unless message.email_notifiable_message?

    reply_mail = ConversationReplyMailer.with(account: message.account).email_reply(message).deliver_now
    failure = delivery_failure(reply_mail)
    return mark_failed(failure) if failure

    Rails.logger.info("Email message #{message.id} sent with source_id: #{reply_mail.message_id}")
    message.update(source_id: reply_mail.message_id)
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: message.account).capture_exception
    mark_failed(delivery_error(e))
  end

  # deliver_now gives nil when the mailer had no SMTP to send with, and the
  # rescue handler's result when the mailer swallowed an SMTP error.
  def delivery_failure(reply_mail)
    return SMTP_NOT_CONFIGURED_ERROR if reply_mail.nil?
    return SMTP_REFUSED_ERROR unless reply_mail.respond_to?(:message_id) && reply_mail.message_id.present?

    nil
  end

  def mark_failed(error)
    Messages::StatusUpdateService.new(message, 'failed', error).perform
  end

  # Keeps the server's own words (the Webmail explains them) without the
  # SMTP password, in case a server ever echoes it back.
  def delivery_error(error)
    text = "#{error.class.name}: #{error.message}"
    password = channel.try(:smtp_password)
    text = text.gsub(password, '[FILTERED]') if password.present? && password.length >= 4
    text.truncate(MAX_ERROR_LENGTH)
  end
end
