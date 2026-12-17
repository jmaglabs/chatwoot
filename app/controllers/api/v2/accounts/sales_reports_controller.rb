# "Vendas" report: funnels, leads and ads of the account (Reports::SalesOverview).
class Api::V2::Accounts::SalesReportsController < Api::V1::Accounts::BaseController
  before_action :check_authorization

  def show
    render json: Reports::SalesOverview.new(account: Current.account, days: params[:days], time_zone: params[:time_zone]).perform
  end

  private

  def check_authorization
    authorize :report, :view?
  end
end
