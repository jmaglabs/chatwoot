# E-mail to the Super Admins when the off-site database copy, its cleanup or its monthly check fails.
class DatabaseBackupMailer < ApplicationMailer
  def failure(recipients, kind, message)
    return email_not_sent { recipients } unless smtp_config_set_or_development?

    @kind = kind
    @message = message
    @action_url = "#{ENV.fetch('FRONTEND_URL', '')}/super_admin/instance_status"
    send_mail_with_liquid(to: recipients, subject: I18n.t("database_backups.mailer.subject.#{kind}", brand_name: brand_name))
  end

  private

  def brand_name
    GlobalConfig.get_value('BRAND_NAME').presence || 'Chatwoot'
  end

  def liquid_locals
    super.merge(brand_name: brand_name,
                title: I18n.t("database_backups.mailer.title.#{@kind}"),
                body: I18n.t("database_backups.mailer.body.#{@kind}"),
                reason_label: I18n.t('database_backups.mailer.reason'),
                reason: @message,
                button: I18n.t('database_backups.mailer.button'))
  end
end
