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

  def self.for_settings(settings, recipient)
    new(InstallationSmtpSettings::Delivery, settings.delivery_settings,
        sender: settings.effective_sender, recipient: recipient, source: :super_admin)
  end

  # The environment settings, through the same class ActionMailer uses for them.
  def self.for_stack(recipient)
    sender = InstallationSmtpSettings.stack_sender || InstallationSmtpSettings::DEFAULT_SENDER
    new(Mail::SMTP, ActionMailer::Base.smtp_settings, sender: sender, recipient: recipient, source: :stack)
  end

  def initialize(delivery_class, settings, sender:, recipient:, source:)
    @delivery_class = delivery_class
    @settings = settings.merge(open_timeout: STEP_TIMEOUT, read_timeout: STEP_TIMEOUT)
    @sender = sender
    @recipient = recipient
    @source = source
  end

  def perform
    email = message
    Timeout.timeout(TOTAL_TIMEOUT) { @delivery_class.new(@settings).deliver!(email) }
    audit(email, :sent)
    Result.new
  rescue StandardError => e
    reason = SmtpFailure.reason(e)
    Rails.logger.warn("SMTP test failed: #{reason} (#{e.class})")
    audit(email, :failed, e)
    Result.new(reason, (server_reply(e) if e.is_a?(Net::ProtocolError)))
  end

  private

  def message
    brand = GlobalConfig.get_value('BRAND_NAME').presence || 'Chatwoot'
    Mail.new(charset: 'UTF-8', from: @sender, to: @recipient,
             subject: I18n.t('super_admin.smtp.test.email_subject', brand_name: brand),
             body: I18n.t('super_admin.smtp.test.email_body', brand_name: brand))
  end

  def audit(email, state, error = nil)
    PlatformEmails::Audit.record(kind: PlatformEmails::Catalog::SMTP_TEST, state: state, error: error, recipients: @recipient,
                                 source: @source, sender: @sender, message_id: email&.message_id)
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
