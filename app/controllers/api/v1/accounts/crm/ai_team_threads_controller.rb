# Central de IA: the chats of the person with the Equipe de IA. Each person
# sees only their own chats. ask sends a question and returns the answer
# (Crm::AiTeam::Central picks the agent and checks the role of the person).
class Api::V1::Accounts::Crm::AiTeamThreadsController < Api::V1::Accounts::Crm::BaseController
  include CrmAiTeamJson
  requires_account_module :ai_agents
  LIMIT = 50
  MESSAGES = 200

  before_action :authorize_central
  before_action :fetch_thread, only: [:show, :ask]

  def index
    threads = CrmAiTeamThread.of(Current.account, current_user).recent_first.limit(LIMIT)
    render json: { payload: threads.map { |thread| ai_team_thread_json(thread) } }
  end

  def show
    messages = @thread.messages.reorder(id: :desc).limit(MESSAGES).to_a.reverse
    render json: ai_team_thread_json(@thread, messages: messages)
  end

  # With content, the first question is asked right away.
  def create
    @thread = CrmAiTeamThread.create!(account: Current.account, user: current_user)
    return render(json: ai_team_thread_json(@thread, messages: [])) if params[:content].blank?

    ask
  end

  def ask
    answer = Crm::AiTeam::Central.new(Current.account_user).ask(@thread, params[:content], agent_kind: agent_kind)
    question = @thread.messages.where(role: 'user').where('id < ?', answer.id).reorder(id: :desc).first
    render json: ai_team_thread_json(@thread.reload, messages: [question, answer].compact)
  rescue Crm::AiTeam::Central::InvalidQuestion => e
    render json: { message: e.message }, status: :unprocessable_content
  end

  private

  def authorize_central
    authorize CrmAiTeamAgent, :index?
  end

  def fetch_thread
    @thread = CrmAiTeamThread.of(Current.account, current_user).find(params[:id])
  end

  def agent_kind
    params[:agent_kind].presence&.to_s
  end
end
