# Who manages the social networks ("Publicações" and "Biblioteca"): administrators and the roles that allow it. Only
# administrators post to Google Business.
module SocialAccess
  extend ActiveSupport::Concern
  include SocialInboxes

  included do
    before_action -> { require_permission!('social_manage') }

    rescue_from Instagram::GraphClient::Error do |error|
      render json: { error: error.message, code: error.kind }, status: :unprocessable_entity
    end
    rescue_from ActiveRecord::RecordInvalid do |error|
      render_social_refusal { error.record.errors.map(&:message).uniq.join(' ') }
    end
  end

  private

  # A profile of Google is enough to post, without Instagram nor Facebook.
  def ensure_social_module
    social_google_profiles.exists? || super
  end

  # The posts made here whose networks the person works with, all of them.
  def social_publications
    # Without the first condition a profile of Google, that is no inbox, would be in here when there are no inboxes at all.
    others = SocialPublicationTarget.where.not(inbox_id: nil).where.not(inbox_id: social_inboxes.select(:id))
    others = others.or(SocialPublicationTarget.to_google.where.not(google_business_profile_id: social_google_profiles.select(:id)))
    Current.account.social_publications.where.not(id: others.select(:publication_id))
  end

  def social_google_profiles
    return GoogleBusinessProfile.none unless Current.account_user&.administrator?

    GoogleBusinessProfile.where(account_id: Current.account.id)
  end

  def google_profiles_payload
    social_google_profiles.includes(:google_business_connection).order(:title, :id)
                          .map { |profile| SocialPresenter.google_profile(profile).merge(can_publish: profile.working?) }
  end

  # What the filters and the times of the pages need.
  def page_meta
    { timezone: SocialPresenter.timezone(Current.account).tzinfo.name,
      inboxes: social_inboxes.includes(:channel).order(:name).map { |inbox| SocialPresenter.inbox(inbox) },
      google_profiles: google_profiles_payload }
  end

  # rescue_from runs outside the locale of the request, and the messages are only written here.
  def render_social_refusal
    switch_locale_using_account_locale { render json: { error: yield }, status: :unprocessable_entity }
  end
end
