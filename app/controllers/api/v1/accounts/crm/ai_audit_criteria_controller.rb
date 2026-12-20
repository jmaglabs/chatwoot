# Critérios of the daily audit (see CrmAiAuditCriterion). Administrators only.
#   POST   /crm/ai_audit_criteria      { crm_ai_audit_criterion: { name, description, weight, scale, active } }
#   PATCH  /crm/ai_audit_criteria/:id  same fields
#   DELETE /crm/ai_audit_criteria/:id  past reviews keep their points
class Api::V1::Accounts::Crm::AiAuditCriteriaController < Api::V1::Accounts::Crm::BaseController
  requires_account_module :ai_agents

  before_action -> { authorize CrmAiSetting, :update? }
  before_action :fetch_criterion, only: [:update, :destroy]

  def create
    CrmAiAuditSetting.for!(Current.account)
    position = CrmAiAuditCriterion.where(account_id: Current.account.id).maximum(:position).to_i + 1
    criterion = CrmAiAuditCriterion.create!(criterion_params.merge(account: Current.account, position: position))
    render json: criterion.payload
  end

  def update
    @criterion.update!(criterion_params)
    render json: @criterion.payload
  end

  def destroy
    @criterion.destroy!
    head :no_content
  end

  private

  def fetch_criterion
    @criterion = CrmAiAuditCriterion.where(account_id: Current.account.id).find(params[:id])
  end

  def criterion_params
    params.require(:crm_ai_audit_criterion).permit(:name, :description, :weight, :scale, :active)
  end
end
