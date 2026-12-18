# E-mail to the account administrators when Meta warns about the WhatsApp account, the number or a
# template (Whatsapp::AccountEvents::Notifier). The text follows the account language.
class AdministratorNotifications::WhatsappAccountMailer < AdministratorNotifications::BaseMailer
  def notice(kind, data, inbox)
    text = Whatsapp::AccountEvents::NoticeText.new(kind, data)
    meta = {
      'body' => text.body,
      'inbox' => I18n.t('whatsapp_account_notices.inbox', name: inbox.name),
      'link' => I18n.t('whatsapp_account_notices.link')
    }
    send_notification(text.title, action_url: inbox_url(inbox), meta: meta)
  end
end
