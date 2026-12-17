# "E-mail" report: numbers of the email inboxes only (Reports::EmailOverview).
class Api::V2::Accounts::EmailReportsController < Api::V1::Accounts::BaseController
  before_action :check_authorization

  def show
    render json: Reports::EmailOverview.new(
      account: Current.account,
      days: params[:days],
      inbox: inbox,
      time_zone: params[:time_zone]
    ).perform
  end

  private

  def check_authorization
    authorize :report, :view?
  end

  # Only an email inbox of this account can be picked; anything else is not found.
  def inbox
    return if params[:inbox_id].blank?

    Current.account.inboxes.where(channel_type: Conversations::ChannelRule::EMAIL_CHANNEL_TYPES).find(params[:inbox_id])
  end
end
