# E-mail to the account administrators when a post did not go out on Instagram or Facebook (Social::Publishing::Settle).
class AdministratorNotifications::SocialMailer < AdministratorNotifications::BaseMailer
  def publication_failed(publication)
    meta = {
      'title' => I18n.t('social.publications.email.title'),
      'caption' => publication.caption.to_s.truncate(120),
      'failures' => failures(publication),
      'link' => I18n.t('social.publications.email.link')
    }
    url = "#{ENV.fetch('FRONTEND_URL', nil)}/app/accounts/#{Current.account.id}/social/posts?view=failed"
    send_notification(I18n.t('social.publications.email.subject'), action_url: url, meta: meta)
  end

  private

  def failures(publication)
    failed = publication.targets.select(&:error_kind)
    return [I18n.t('social.publications.failures.no_network.title')] if failed.empty?

    failed.map do |target|
      texts = "social.publications.failures.#{target.error_kind}"
      "#{InstagramCommentPresenter.inbox_name(target.inbox)}: #{I18n.t("#{texts}.title")} #{I18n.t("#{texts}.help")}"
    end
  end
end
