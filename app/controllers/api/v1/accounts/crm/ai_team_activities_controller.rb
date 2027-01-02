# Registro de atividades da Equipe de IA: everything the agents answered, did
# or proposed. Administrators see the whole account; the others what they
# asked, and without the Chat only what is of the agents that work for every system.
# Filters: agent_kind (with the parts that answer as it), status. 50 per page, newest first.
#
#   POST /crm/ai_team_activities/:id/approve   runs a proposal (e.g. creates the leads of the Prospector)
#   POST /crm/ai_team_activities/:id/reject    discards it
# See Crm::AiTeam::Decision for who may decide.
class Api::V1::Accounts::Crm::AiTeamActivitiesController < Api::V1::Accounts::Crm::BaseController
  include CrmAiTeamJson

  # The Equipe de IA belongs to every system: who is not in the Chat only reaches the agents that work
  # for all of them (CrmAiTeamActivity.within_reach_of).
  account_system :any
  requires_account_module :ai_agents
  PER_PAGE = 50

  def index
    authorize CrmAiTeamAgent, :index?
    page = [params[:page].to_i, 1].max
    rows = scope.recent_first.offset((page - 1) * PER_PAGE).limit(PER_PAGE + 1).to_a
    activities = rows.first(PER_PAGE)
    users = users_of(activities)
    conversations = display_ids_of(activities)
    render json: { payload: activities.map { |activity| ai_team_activity_json(activity, users, conversations) },
                   next_page: rows.size > PER_PAGE ? page + 1 : nil }
  end

  def approve
    decide(:approve!)
  end

  def reject
    decide(:reject!)
  end

  private

  def decide(decision)
    authorize CrmAiTeamAgent, :index?
    activity = scope.find(params[:id])
    Crm::AiTeam::Decision.new(activity, Current.account_user).public_send(decision)
    render json: ai_team_activity_json(activity, users_of([activity]), display_ids_of([activity]))
  rescue Crm::AiTeam::Decision::NotAllowed
    render json: { message: I18n.t('crm_ai_team.errors.not_allowed') }, status: :forbidden
  rescue Crm::AiTeam::Decision::AlreadyDecided
    render json: { message: I18n.t('crm_ai_team.errors.already_decided') }, status: :unprocessable_content
  rescue Crm::AiTeam::Decision::Failed => e
    render json: { message: e.message }, status: :unprocessable_content
  end

  def users_of(activities)
    User.where(id: activities.flat_map { |activity| [activity.user_id, activity.decided_by_id] }.compact.uniq).index_by(&:id)
  end

  # The conversation links of the screen use the number the team sees.
  def display_ids_of(activities)
    ids = activities.filter_map(&:conversation_id).uniq
    Current.account.conversations.where(id: ids).pluck(:id, :display_id).to_h
  end

  def scope
    rows = CrmAiTeamActivity.where(account_id: Current.account.id).within_reach_of(Current.account_user)
    return rows if action_name != 'index' && Current.account_user.administrator?

    rows = rows.where(user_id: current_user.id) unless Current.account_user.administrator?
    rows = rows.where(agent_kind: agent_kinds) if params[:agent_kind].present?
    rows = rows.where(status: params[:status]) if params[:status].present?
    rows
  end

  # An agent with its parts that answer as it (the Curador with the Treinador).
  def agent_kinds
    kind = params[:agent_kind].to_s
    [kind, *Crm::AiTeam::Catalog.chat_parts(kind)]
  end
end
