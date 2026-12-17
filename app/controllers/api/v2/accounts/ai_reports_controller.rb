# "IA" report: what the CRM AI agents did with customers (Reports::AiOverview).
class Api::V2::Accounts::AiReportsController < Api::V1::Accounts::BaseController
  before_action :check_authorization

  def show
    render json: Reports::AiOverview.new(account: Current.account, days: params[:days], time_zone: params[:time_zone]).perform
  end

  private

  def check_authorization
    authorize :report, :view?
  end
end
