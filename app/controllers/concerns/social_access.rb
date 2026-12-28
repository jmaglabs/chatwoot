# Who manages the social networks ("Publicações" and "Biblioteca"): administrators and the roles that allow it.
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

  # The posts made here whose networks the person works with, all of them.
  def social_publications
    others = SocialPublicationTarget.where.not(inbox_id: social_inboxes.select(:id)).select(:publication_id)
    Current.account.social_publications.where.not(id: others)
  end

  # What the filters and the times of the pages need.
  def page_meta
    { timezone: SocialPresenter.timezone(Current.account).tzinfo.name,
      inboxes: social_inboxes.includes(:channel).order(:name).map { |inbox| SocialPresenter.inbox(inbox) } }
  end

  # rescue_from runs outside the locale of the request, and the messages are only written here.
  def render_social_refusal
    switch_locale_using_account_locale { render json: { error: yield }, status: :unprocessable_entity }
  end
end
