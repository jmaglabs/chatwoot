# Atendimento: the monthly limit of AI spending is near or was reached.
# Only administrators, who can change the limit. Acknowledge ("Ciente") closes it.
class Api::V1::Accounts::Crm::AiBudgetAlertsController < Api::V1::Accounts::Crm::BaseController
  # The AI of the account (keys, main AI, budget and usage) serves every system.
  account_system :any
  requires_account_module :ai_agents
  LIMIT = 100

  before_action { authorize CrmAiSetting, :show? }

  def index
    @alerts = (params[:status] == 'released' ? alerts.closed(month) : alerts.alerts(month)).includes(:acknowledged_by).recent_first.limit(LIMIT)
  end

  # Count for the sidebar badge and the page tabs.
  def summary
    render json: { open: alerts.alerts(month).count }
  end

  def acknowledge
    @alert = alerts.find(params[:id])
    @alert.acknowledge!(current_user)
    render :show
  end

  private

  def alerts
    CrmAiBudgetAlert.where(account_id: Current.account.id)
  end

  def month
    @month ||= Crm::Ai::Budget.current_month(Current.account)
  end
end
