# "Vendas" report: funnels, leads and ads of the account (Reports::SalesOverview).
class Api::V2::Accounts::SalesReportsController < Api::V1::Accounts::BaseController
  before_action :check_authorization

  def show
    render json: Reports::SalesOverview.new(
      account: Current.account, days: params[:days], time_zone: params[:time_zone], with_money: ads_money?
    ).perform
  end

  private

  # The spend of the ads is for administrators, whoever else may see reports.
  def ads_money?
    Current.account_user&.administrator? && AccountModules.enabled?(Current.account, 'crm_ads')
  end

  def check_authorization
    authorize :report, :view?
  end
end
