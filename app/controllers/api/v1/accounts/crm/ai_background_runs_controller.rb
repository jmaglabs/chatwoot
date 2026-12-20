# Uso da IA > Em segundo plano: AI work that does not answer a customer (see
# Crm::Ai::BackgroundActivity). Administrators only. Filters: kind, date
# (YYYY-MM-DD, a day in the account time zone) or days (1, 7, 30 or 90; 7 by default).
class Api::V1::Accounts::Crm::AiBackgroundRunsController < Api::V1::Accounts::Crm::BaseController
  requires_account_module :ai_agents

  def index
    authorize CrmAiSetting, :index?
    @activity = Crm::Ai::BackgroundActivity.new(Current.account, kind: params[:kind], date: params[:date], days: params[:days])
    @rows = @activity.rows
  end
end
