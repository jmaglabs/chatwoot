# Accesses for an external AI to configure the AI agents through the MCP server (CrmAiMcpAccess).
# Administrators only. The key comes back once, in the answer of create; DELETE revokes the access.
class Api::V1::Accounts::Crm::AiMcpAccessesController < Api::V1::Accounts::Crm::BaseController
  requires_account_module :ai_agents
  rescue_from ActiveRecord::RecordInvalid, with: :render_access_invalid

  before_action { authorize CrmAiMcpAccess }
  before_action :fetch_access, only: %i[update destroy]

  def index
    render json: { payload: accesses.includes(:created_by).order(:created_at, :id).map { |access| access_json(access) },
                   meta: { max_name: CrmAiMcpAccess::MAX_NAME, max_accesses: CrmAiMcpAccess::MAX_PER_ACCOUNT } }
  end

  def create
    access = CrmAiMcpAccess.create!(access_params.merge(account: Current.account, created_by: Current.user))
    response.set_header('Cache-Control', 'no-store')
    render json: { payload: access_json(access).merge(token: access.token) }, status: :created
  end

  def update
    @access.update!(access_params)
    render json: { payload: access_json(@access) }
  end

  def destroy
    @access.revoke!
    head :no_content
  end

  private

  def accesses
    CrmAiMcpAccess.not_revoked.where(account_id: Current.account.id)
  end

  def fetch_access
    @access = accesses.find(params[:id])
  end

  def access_params
    params.permit(:name, *CrmAiMcpAccess::PERMISSIONS)
  end

  # working: false when who created it left the account or is no longer an administrator.
  def access_json(access)
    access.slice(:id, :name, :token_hint, *CrmAiMcpAccess::PERMISSIONS)
          .merge(created_by: access.created_by&.name, created_at: access.created_at.iso8601,
                 last_used_at: access.last_used_at&.iso8601, working: access.creator_is_administrator?)
  end

  def render_access_invalid(exception)
    errors = exception.record.errors
    render json: { message: errors.map(&:message).uniq.join(' '), attributes: errors.attribute_names }, status: :unprocessable_content
  end
end
