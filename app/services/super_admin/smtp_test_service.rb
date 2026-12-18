# Sends one test email straight through the SMTP server and reports what went wrong. It does not go through a mailer:
# ApplicationMailer only logs some SMTP errors, so a test there could look like a success.
class SuperAdmin::SmtpTestService
  Result = Struct.new(:error, :detail) do
    def success?
      error.nil?
    end
  end

  STEP_TIMEOUT = 5
  # Below the 15 seconds that rack-timeout allows for a request.
  TOTAL_TIMEOUT = 12
  DETAIL_LENGTH = 200
  # Checked in this order: the first match wins.
  REASONS = {
    address_not_allowed: [SafeMailServer::DisallowedAddressError],
    server_not_found: [SocketError],
    connection_dropped: [Errno::ECONNRESET, Errno::EPIPE, EOFError],
    timeout: [Timeout::Error, Errno::ETIMEDOUT],
    connection_refused: [SystemCallError],
    invalid_settings: [ArgumentError]
  }.freeze

  def self.for_settings(settings, recipient)
    new(InstallationSmtpSettings::Delivery, settings.delivery_settings, sender: settings.effective_sender, recipient: recipient)
  end

  # The environment settings, through the same class ActionMailer uses for them.
  def self.for_stack(recipient)
    sender = InstallationSmtpSettings.stack_sender || InstallationSmtpSettings::DEFAULT_SENDER
    new(Mail::SMTP, ActionMailer::Base.smtp_settings, sender: sender, recipient: recipient)
  end

  def initialize(delivery_class, settings, sender:, recipient:)
    @delivery_class = delivery_class
    @settings = settings.merge(open_timeout: STEP_TIMEOUT, read_timeout: STEP_TIMEOUT)
    @sender = sender
    @recipient = recipient
  end

  def perform
    Timeout.timeout(TOTAL_TIMEOUT) { @delivery_class.new(@settings).deliver!(message) }
    Result.new
  rescue StandardError => e
    reason = reason_for(e)
    Rails.logger.warn("SMTP test failed: #{reason} (#{e.class})")
    Result.new(reason, (server_reply(e) if e.is_a?(Net::ProtocolError)))
  end

  private

  def message
    brand = GlobalConfig.get_value('BRAND_NAME').presence || 'Chatwoot'
    Mail.new(charset: 'UTF-8', from: @sender, to: @recipient,
             subject: I18n.t('super_admin.smtp.test.email_subject', brand_name: brand),
             body: I18n.t('super_admin.smtp.test.email_body', brand_name: brand))
  end

  def reason_for(error)
    return error.message.match?(/certificate|hostname/i) ? :certificate : :wrong_security if error.is_a?(OpenSSL::SSL::SSLError)

    REASONS.find { |_reason, classes| classes.any? { |error_class| error.is_a?(error_class) } }&.first || smtp_reason_for(error)
  end

  def smtp_reason_for(error)
    case error
    when Net::SMTPUnsupportedCommand then :starttls_unsupported
    when Net::SMTPAuthenticationError then error.message.match?(/starttls|encryption required/i) ? :wrong_security : :login_refused
    when Net::ProtocolError then :message_refused
    else :unexpected
    end
  end

  # What the server answered, cleaned: it is text from an outside server and it may repeat the credentials.
  def server_reply(error)
    text = error.message.to_s.dup.force_encoding(Encoding::UTF_8).scrub('').gsub(/[[:cntrl:]]/, ' ').squish
    user_name, password = @settings.values_at(:user_name, :password).map(&:to_s)
    secrets = [user_name, password].compact_blank
    # AUTH LOGIN sends each one in Base64 and AUTH PLAIN sends both together.
    secrets += [*secrets, "\0#{user_name}\0#{password}"].map { |secret| Base64.strict_encode64(secret) }
    secrets.sort_by { |secret| -secret.length }.each { |secret| text = text.gsub(secret, '***') }
    text.truncate(DETAIL_LENGTH).presence
  end
end
