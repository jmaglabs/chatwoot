# Cases of Atendimento. Only the internal AI agent (and the support
# triage pilot) opens a case, through Crm::AiAgents::Actions; people take it
# ("Assumir"), answer it (reply: the AI tells the customer, see
# Crm::SupportCases), close it (resolve) and read it here. Creating one through
# the API is refused with 403 for everyone.
class Api::V1::Accounts::SupportCasesController < Api::V1::Accounts::BaseController
  requires_account_module :support_cases
  before_action :require_staff!
  before_action -> { require_permission!('conversation_reply') }, only: [:reply, :retry_reply]
  before_action :find_support_case, except: [:index, :summary, :create]
  rescue_from Crm::SupportCases::Reply::Refused, with: :render_refused

  STATUS_SCOPES = { 'open' => :unacknowledged, 'acknowledged' => :acknowledged, 'resolved' => :resolved }.freeze

  def index
    @support_cases = filtered_cases
                     .includes(:acknowledged_by, :resolved_by, :crm_ai_agent, conversation: [:inbox, :contact])
                     .order(created_at: :desc, id: :desc).page(params[:page]).per(25)
  end

  # Counts for the sidebar badge of Atendimento, which has no emails.
  def summary
    cases = alert_scope.attendance_cases
    render json: { open: cases.unacknowledged.count, acknowledged: cases.acknowledged.count }
  end

  def show; end

  def create
    render json: { message: I18n.t('support_cases.errors.ai_only') }, status: :forbidden
  end

  def acknowledge
    @support_case.acknowledge!(current_user)
    render :show
  end

  def resolve
    @support_case.resolve!(resolution: params.permit(:resolution).require(:resolution), user: current_user)
    render :show
  end

  # outcome: done, ask_customer, escalate or close; request_token: the same for
  # every try of one click, so it counts once. guidance (with done): also kept
  # as guidance for the AI; save_to_knowledge: and suggested for the knowledge base.
  def reply
    reply = Crm::SupportCases::Reply.new(support_case: @support_case, user: current_user, outcome: params[:outcome],
                                         content: params[:content], request_token: params[:request_token],
                                         guidance: params[:guidance], save_to_knowledge: params[:save_to_knowledge])
    reply.perform
    @guidance = reply.guidance_result
    render_current
  end

  def retry_reply
    Crm::SupportCases::Retry.new(support_case: @support_case, user: current_user).perform
    render_current
  end

  def stop_waiting
    Crm::SupportCases.stop_waiting!(@support_case, current_user)
    render_current
  end

  private

  def render_current
    @support_case.events.reset
    render :show
  end

  def render_refused(error)
    render json: { message: error.message, code: error.code }, status: :unprocessable_entity
  end

  def require_staff!
    return if current_user.is_a?(User) && Current.account_user.present?

    raise Pundit::NotAuthorizedError
  end

  def permitted_conversations
    alert_scope.conversations
  end

  def support_cases
    alert_scope.cases
  end

  def alert_scope
    @alert_scope ||= Crm::AiAlertScope.new(Current.account, current_user)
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
