# E-mail to the account administrators when a post did not go out on Instagram, Facebook or Google Business (Social::Publishing::Settle).
class AdministratorNotifications::SocialMailer < AdministratorNotifications::BaseMailer
  def publication_failed(publication)
    texts = publication.story? ? 'social.stories.email' : 'social.publications.email'
    meta = {
      'title' => I18n.t("#{texts}.title"),
      'caption' => publication.caption.to_s.truncate(120),
      'failures' => failures(publication),
      'link' => I18n.t("#{texts}.link")
    }
    send_notification(I18n.t("#{texts}.subject"), action_url: page_url("#{page_of(publication)}?view=failed"), meta: meta)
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
    send_notification(I18n.t("#{texts}.subject"), action_url: page_url('social/stories?view=automatic'), meta: meta)
  end

  private

  # What only goes to Google is in the page of its own.
  def page_of(publication)
    return 'social/stories' if publication.story?

    publication.targets.any? && publication.targets.all?(&:google?) ? 'google-business/posts' : 'social/posts'
  end

  def page_url(page)
    "#{ENV.fetch('FRONTEND_URL', nil)}/app/accounts/#{Current.account.id}/#{page}"
  end

  def failures(publication)
    failed = publication.targets.select(&:error_kind)
    return [I18n.t('social.publications.failures.no_network.title')] if failed.empty?

    failed.map do |target|
      "#{place(target)}: #{SocialPresenter.failure(target).values_at(:title, :help).join(' ')}"
    end
  end

  def place(target)
    return InstagramCommentPresenter.inbox_name(target.inbox) unless target.google?

    SocialPresenter.google_profile(target.google_business_profile)[:label]
  end
end
