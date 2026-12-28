# The networks a post can go to, and whether each login lets us post there.
class Api::V1::Accounts::Social::ConnectionsController < Api::V1::Accounts::BaseController
  include SocialAccess

  def index
    render json: {
      payload: social_inboxes.includes(:channel).order(:name).map { |inbox| payload(inbox) },
      meta: { timezone: SocialPresenter.timezone(Current.account).tzinfo.name }
    }
  end

  private

  def payload(inbox)
    SocialPresenter.inbox(inbox).merge(can_publish: inbox.channel.reauthorization_required? ? false : Social::Permissions.new(inbox).granted?)
  end
end
