# Cases of the Central de alertas. Only the internal AI agent (and the support
# triage pilot) opens a case, through Crm::AiAgents::Actions; people take it
# ("Assumir"), resolve it and read it here. Creating one through the API is
# refused with 403 for everyone.
class Api::V1::Accounts::SupportCasesController < Api::V1::Accounts::BaseController
  requires_account_module :support_cases
  before_action :require_staff!
  before_action :find_support_case, only: [:show, :acknowledge, :resolve]

  STATUS_SCOPES = { 'open' => :unacknowledged, 'acknowledged' => :acknowledged, 'resolved' => :resolved }.freeze

  def index
    @support_cases = filtered_cases
                     .includes(:acknowledged_by, :resolved_by, conversation: [:inbox, :contact])
                     .order(created_at: :desc, id: :desc).page(params[:page]).per(25)
  end

  # Counts for the sidebar badge and the tabs of the Central de alertas.
  def summary
    render json: { open: support_cases.unacknowledged.count, acknowledged: support_cases.acknowledged.count }
  end

  def show; end

  def create
    render json: { message: 'Cases are opened by the AI agent only' }, status: :forbidden
  end

  def acknowledge
    @support_case.acknowledge!(current_user)
    render :show
  end

  def resolve
    @support_case.resolve!(resolution: params.permit(:resolution).require(:resolution), user: current_user)
    render :show
  end

  private

  def require_staff!
    return if current_user.is_a?(User) && Current.account_user.present?

    raise Pundit::NotAuthorizedError
  end

  def permitted_conversations
    @permitted_conversations ||= Conversations::PermissionFilterService.new(
      Current.account.conversations, current_user, Current.account
    ).perform
  end

  def support_cases
    SupportCase.where(conversation_id: permitted_conversations.select(:id))
  end

  # status: open (new), acknowledged (taken), resolved; several may be sent.
  # Without it, every case not resolved yet (the conversation panel).
  def filtered_cases
    relation = status_relation
    return relation if params[:conversation_id].blank?

    relation.where(conversation: permitted_conversations.find_by!(display_id: params[:conversation_id]))
  end

  def status_relation
    scopes = Array(params[:status].presence).map(&:to_s).filter_map { |status| STATUS_SCOPES[status] }
    return support_cases.open if scopes.empty?

    scopes.map { |scope| support_cases.public_send(scope) }.reduce(:or)
  end

  def find_support_case
    @support_case = support_cases.includes(:conversation).find(params[:id])
  end
end
