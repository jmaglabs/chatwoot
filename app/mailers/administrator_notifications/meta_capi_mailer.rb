# E-mail to the account administrators when the Meta Conversions API needs
# attention (MetaCapi::Alert). The text follows the account language.
class AdministratorNotifications::MetaCapiMailer < AdministratorNotifications::BaseMailer
  def alert(kind, message)
    subject = I18n.t("meta_capi.alerts.#{kind}.subject")
    meta = {
      'title' => I18n.t("meta_capi.alerts.#{kind}.body"),
      'message' => message.to_s.truncate(255),
      'link' => I18n.t('meta_capi.alerts.link')
    }
    send_notification(subject, action_url: settings_url('meta'), meta: meta)
  end
end
