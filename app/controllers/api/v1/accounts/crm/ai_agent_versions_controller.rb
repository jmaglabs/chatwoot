# History of one AI agent: what was published, by whom, and back to an old
# version. Restoring publishes it right away as a new version, so nothing is
# lost. Administrators only.
class Api::V1::Accounts::Crm::AiAgentVersionsController < Api::V1::Accounts::Crm::BaseController
  include CrmAiAgentErrors

  requires_account_module :ai_agents
  before_action :fetch_agent

  def index
    @versions = @agent.versions.includes(:user, :mcp_access).newest_first.to_a
  end

  def show
    @version = @agent.versions.find(params[:id])
  end

  def restore
    version = @agent.versions.find(params[:id])
    missing = Crm::AiAgents::Versions.new(@agent, user: Current.user).restore!(version)
    render json: { number: @agent.reload.published_version, missing_fields: missing, off_knowledge: Crm::AiAgents::Config.off_knowledge(@agent) }
  end

  private

  def fetch_agent
    @agent = CrmAiAgent.where(account_id: Current.account.id).find(params[:ai_agent_id])
    authorize @agent, :update?
  end
end
