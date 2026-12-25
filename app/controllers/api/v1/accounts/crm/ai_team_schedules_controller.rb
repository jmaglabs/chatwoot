# Central de IA: questions the person asked to be answered again every day at
# an hour ("Agendar todo dia às 8h"). Each person sees and changes only their
# own; the agent must be one they may ask in the Central (never the Auditor,
# which only rates the service once a day).
class Api::V1::Accounts::Crm::AiTeamSchedulesController < Api::V1::Accounts::Crm::BaseController
  include CrmAiTeamJson
  requires_account_module :ai_agents

  before_action :authorize_central
  before_action :fetch_schedule, only: [:update, :destroy]

  def index
    schedules = CrmAiTeamSchedule.of(Current.account, current_user).order(:hour, :id)
    render json: { payload: schedules.map { |schedule| ai_team_schedule_json(schedule) } }
  end

  def create
    kind = params[:agent_kind].to_s
    return render_not_allowed unless Crm::AiTeam::Catalog.allowed?(Current.account_user, Crm::AiTeam::Catalog.chat_host(kind))
    return render_not_in_chat(kind) unless Crm::AiTeam::Catalog.answers?(kind)

    schedule = CrmAiTeamSchedule.new(account: Current.account, user: current_user, agent_kind: kind,
                                     prompt: params[:prompt].to_s.strip, hour: params[:hour].presence || 8, thread: own_thread)
    save(schedule)
  end

  def update
    @schedule.assign_attributes(params.permit(:enabled, :hour))
    save(@schedule)
  end

  def destroy
    @schedule.destroy!
    head :no_content
  end

  private

  def authorize_central
    authorize CrmAiTeamAgent, :index?
  end

  def fetch_schedule
    @schedule = CrmAiTeamSchedule.of(Current.account, current_user).find(params[:id])
  end

  def own_thread
    return if params[:thread_id].blank?

    CrmAiTeamThread.of(Current.account, current_user).find_by(id: params[:thread_id])
  end

  def save(schedule)
    if schedule.save
      render json: ai_team_schedule_json(schedule)
    else
      render json: { message: schedule.errors.full_messages.to_sentence }, status: :unprocessable_content
    end
  end

  def render_not_allowed
    render json: { message: I18n.t('crm_ai_team.errors.not_allowed') }, status: :forbidden
  end

  def render_not_in_chat(kind)
    agent = I18n.t("crm_ai_team.agents.#{kind}")
    render json: { message: I18n.t('crm_ai_team.unusable.not_in_chat', agent: agent) }, status: :unprocessable_content
  end
end
