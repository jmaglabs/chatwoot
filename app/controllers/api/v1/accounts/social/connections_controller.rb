# The networks a post can go to, and whether each login lets us post and take care of the comments there.
# The profiles of Google Business come apart: they are not inboxes.
class Api::V1::Accounts::Social::ConnectionsController < Api::V1::Accounts::BaseController
  include SocialAccess

  def index
    render json: {
      payload: social_inboxes.includes(:channel).order(:name).map { |inbox| payload(inbox) },
      google_profiles: google_profiles_payload,
      meta: { timezone: SocialPresenter.timezone(Current.account).tzinfo.name }
    }
  end

  private

  def payload(inbox)
    permissions = Social::Permissions.new(inbox) unless inbox.channel.reauthorization_required?
    SocialPresenter.inbox(inbox).merge(can_publish: permissions ? permissions.granted? : false,
                                       can_comment: permissions ? permissions.granted?(:comment) : false)
  end
end
