# Actions in other systems the AI agents wait for a person to allow
# (CrmAiActionApproval, agent.action_autonomy 'ask'). Administrators and the
# roles that manage AI agents. approve runs the action now, once.
class Api::V1::Accounts::Crm::AiActionApprovalsController < Api::V1::Accounts::Crm::BaseController
  requires_account_module :ai_agents
  LIMIT = 100

  before_action :fetch_approval, only: %i[approve reject]

  def index
    authorize CrmAiActionApproval, :index?
    @approvals = scope.waiting.includes(:crm_ai_agent, :conversation).order(:created_at, :id).limit(LIMIT)
    @count = scope.waiting.count
  end

  def approve
    authorize @approval, :approve?
    decide(:approve!)
  end

  def reject
    authorize @approval, :reject?
    decide(:reject!)
  end

  private

  def scope
    CrmAiActionApproval.where(account_id: Current.account.id)
  end

  def fetch_approval
    @approval = scope.find(params[:id])
  end

  def decide(decision)
    Crm::AiTools::ApprovalDecision.new(@approval, user: Current.user).public_send(decision)
    render :show
  rescue Crm::AiTools::ApprovalDecision::Refused => e
    render json: { message: CrmAiAgent.error_text("approval_#{e.code}") }, status: :unprocessable_entity
  end
end
