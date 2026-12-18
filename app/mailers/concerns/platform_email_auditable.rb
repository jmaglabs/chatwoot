# Records each email of the allowed mailers (PlatformEmails::Catalog) for Super Admin > Monitor > Email audit.
# The callback runs before `rescue_from`, so it also sees the SMTP errors that ApplicationMailer only logs.
module PlatformEmailAuditable
  extend ActiveSupport::Concern

  included { around_deliver :audit_delivery }

  private

  def audit_delivery
    yield
    audit_message(:sent)
  rescue StandardError => e
    audit_message(:failed, e)
    raise
  end

  # For mailers that give up when there is no email server. The block returns who would receive the email.
  def email_not_sent(&)
    @unsent_recipients = PlatformEmails::Audit.safely(&) || []
    nil
  end

  def audit_message(state, error = nil)
    return audit_email { { state: :skipped, recipients: @unsent_recipients, source: PlatformEmails::Audit::NO_SERVER } } if @unsent_recipients
    return unless @_mail_was_called && message.perform_deliveries

    audit_email do
      { state: state, error: error, recipients: message.to, sender: message[:from]&.decoded, message_id: message.message_id,
        source: message.delivery_method.is_a?(InstallationSmtpSettings::Delivery) ? :super_admin : InstallationSmtpSettings.stack_source }
    end
  end

  # The email failed before it was ready, so there is no message to read.
  def audit_unbuilt_email(recipients, error)
    reason = error.is_a?(InstallationSmtpSettings::UnreadablePasswordError) ? 'password_unreadable' : 'build_failed'
    audit_email { { state: :failed, recipients: recipients, reason: reason, source: InstallationSmtpSettings.source } }
  end

  def audit_email
    PlatformEmails::Audit.safely do
      kind = PlatformEmails::Catalog.kind_for(self.class.name, action_name, @resource)
      next unless kind

      account_id = params.try(:[], :account)&.id || (PlatformEmails::Catalog.invitation_account_id(@resource) if @resource)
      PlatformEmails::Audit.record(kind: kind, account_id: account_id, **yield)
    end
  end
end
