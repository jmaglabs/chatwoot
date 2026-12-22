# Registro de atividades da Equipe de IA: everything the agents answered, did
# or proposed. Administrators see the whole account; the others what they
# asked. Filters: agent_kind, status. 50 per page, newest first.
class Api::V1::Accounts::Crm::AiTeamActivitiesController < Api::V1::Accounts::Crm::BaseController
  include CrmAiTeamJson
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

  private

  def users_of(activities)
    User.where(id: activities.flat_map { |activity| [activity.user_id, activity.decided_by_id] }.compact.uniq).index_by(&:id)
  end

  # The conversation links of the screen use the number the team sees.
  def display_ids_of(activities)
    ids = activities.filter_map(&:conversation_id).uniq
    Current.account.conversations.where(id: ids).pluck(:id, :display_id).to_h
  end

  def scope
    rows = CrmAiTeamActivity.where(account_id: Current.account.id)
    rows = rows.where(user_id: current_user.id) unless Current.account_user.administrator?
    rows = rows.where(agent_kind: params[:agent_kind]) if params[:agent_kind].present?
    rows = rows.where(status: params[:status]) if params[:status].present?
    rows
  end
end
