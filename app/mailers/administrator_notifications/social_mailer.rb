# E-mail to the account administrators when a post did not go out on Instagram or Facebook (Social::Publishing::Settle).
class AdministratorNotifications::SocialMailer < AdministratorNotifications::BaseMailer
  def publication_failed(publication)
    texts = publication.story? ? 'social.stories.email' : 'social.publications.email'
    meta = {
      'title' => I18n.t("#{texts}.title"),
      'caption' => publication.caption.to_s.truncate(120),
      'failures' => failures(publication),
      'link' => I18n.t("#{texts}.link")
    }
    page = publication.story? ? 'stories' : 'posts'
    send_notification(I18n.t("#{texts}.subject"), action_url: page_url("#{page}?view=failed"), meta: meta)
  end

  # A time of the automatic stories passed and nothing was sent (Social::Stories::RunRule).
  def story_rule_failed(slot)
    texts = 'social.stories.rule_email'
    meta = {
      'title' => I18n.t("#{texts}.title"),
      'caption' => slot.rule.name,
      'failures' => [slot.error_detail.presence || I18n.t("social.stories.slot_errors.#{slot.error_kind}")],
      'link' => I18n.t("#{texts}.link")
    }
    send_notification(I18n.t("#{texts}.subject"), action_url: page_url('stories?view=automatic'), meta: meta)
  end

  private

  def page_url(page)
    "#{ENV.fetch('FRONTEND_URL', nil)}/app/accounts/#{Current.account.id}/social/#{page}"
  end

  def failures(publication)
    failed = publication.targets.select(&:error_kind)
    return [I18n.t('social.publications.failures.no_network.title')] if failed.empty?

    failed.map do |target|
      texts = "social.publications.failures.#{target.error_kind}"
      "#{InstagramCommentPresenter.inbox_name(target.inbox)}: #{I18n.t("#{texts}.title")} #{I18n.t("#{texts}.help")}"
    end
  end
end
