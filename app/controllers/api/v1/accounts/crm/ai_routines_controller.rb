# "Rotinas": requests that repeat at set times, for who manages the AI agents.
# The ones of the general agent (no agent_id) are for administrators: it reads
# the goals and numbers of the account.
#
#   GET    /crm/ai_routines      -> { payload, max, general_agent_on }
#   POST   /crm/ai_routines      { title:, request:, agent_id:, frequency:, weekday:, month_day:, hour:, enabled: }
#   PATCH  /crm/ai_routines/:id
#   DELETE /crm/ai_routines/:id
class Api::V1::Accounts::Crm::AiRoutinesController < Api::V1::Accounts::Crm::BaseController
  requires_account_module :ai_agents

  before_action -> { authorize CrmAiAgent, :create? }
  before_action :set_routine, only: [:update, :destroy]

  def index
    render json: { payload: routines.order(:id).map { |routine| routine_json(routine) }, max: CrmAiRoutine::MAX_PER_ACCOUNT,
                   general_agent_on: CrmAiTeamAgent.for(Current.account, Crm::AiTeam::Agents::Coordinator::KIND).enabled? }
  end

  def create
    save(routines.new, :created)
  end

  def update
    return refuse if @routine.general? && !administrator?

    save(@routine, :ok)
  end

  def destroy
    return refuse if @routine.general? && !administrator?

    @routine.destroy!
    head :ok
  end

  private

  def routines
    CrmAiRoutine.where(account_id: Current.account.id)
  end

  def set_routine
    @routine = routines.find(params[:id])
  end

  def administrator?
    Current.account_user.administrator?
  end

  def save(routine, status)
    routine.assign_attributes(routine_params)
    return refuse if routine.general? && !administrator?

    # It runs as whoever saved it last.
    routine.user = Current.user
    return render json: { message: routine.errors.full_messages.to_sentence }, status: :unprocessable_content unless routine.save

    render json: routine_json(routine), status: status
  end

  def refuse
    render json: { message: I18n.t('crm_ai_routines.errors.general_admin_only') }, status: :forbidden
  end

  def routine_params
    params.permit(:title, :request, :agent_id, :frequency, :weekday, :month_day, :hour, :enabled)
  end

  def routine_json(routine)
    { id: routine.id, title: routine.title, request: routine.request, agent_id: routine.agent_id, frequency: routine.frequency,
      weekday: routine.weekday, month_day: routine.month_day, hour: routine.hour, enabled: routine.enabled,
      last_run_on: routine.last_run_on&.iso8601, last_error: routine.last_error, thread_id: routine.thread_id }
  end
end
