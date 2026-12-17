class Api::V1::Accounts::Crm::MetricsController < Api::V1::Accounts::Crm::BaseController
  requires_account_module :crm_funnels
  def show
    render json: Crm::Funnels::MetricsService.new(funnel: funnel, days: params[:days]).perform
  end
end
