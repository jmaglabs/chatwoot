# "Ligações" report: WhatsApp voice calls of the account (Reports::CallsOverview).
class Api::V2::Accounts::CallReportsController < Api::V1::Accounts::BaseController
  before_action :check_authorization

  def show
    render json: Reports::CallsOverview.new(account: Current.account, days: params[:days], time_zone: params[:time_zone]).perform
  end

  private

  def check_authorization
    authorize :report, :view?
  end
end
