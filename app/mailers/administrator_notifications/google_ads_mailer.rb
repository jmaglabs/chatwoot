# E-mail to the account administrators when the Google Ads cost stops updating
# (Crm::AdSpend::AccessLoss). The text follows the account language.
class AdministratorNotifications::GoogleAdsMailer < AdministratorNotifications::BaseMailer
  def alert(kind, message)
    meta = {
      'title' => I18n.t("google_ads.alerts.#{kind}.body"),
      'message' => message.to_s.truncate(255),
      'link' => I18n.t('google_ads.alerts.link')
    }
    send_notification(I18n.t("google_ads.alerts.#{kind}.subject"), action_url: settings_url('google-ads'), meta: meta)
  end
end
