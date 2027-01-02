# The "Visão geral" of the social networks: the numbers kept here about what the account connected. Every person of the
# system opens it, and each block comes only to who opens its page (Social::Overview::Scope).
#
# GET .../social/overview { days: 7, 30 or 90 } -> Social::Overview#perform
class Api::V1::Accounts::Social::OverviewsController < Api::V1::Accounts::BaseController
  account_system :social
  before_action :ensure_person

  def show
    render json: Social::Overview.new(account: Current.account, account_user: Current.account_user,
                                      inboxes: Current.user.assigned_inboxes, days: params[:days]).perform
  end

  private

  def ensure_person
    raise Pundit::NotAuthorizedError unless Current.user.is_a?(User)
  end
end
