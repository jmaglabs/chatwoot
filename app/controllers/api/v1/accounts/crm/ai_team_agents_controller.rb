# Equipe de IA: the agents of the account. index for everyone (the Central
# shows only the ones the person may ask); update for administrators (on/off,
# autonomy, limits, business hours).
class Api::V1::Accounts::Crm::AiTeamAgentsController < Api::V1::Accounts::Crm::BaseController
  include CrmAiTeamJson
  requires_account_module :ai_agents

  def index
    authorize CrmAiTeamAgent, :index?
    agents = CrmAiTeamAgent.all_for(Current.account)
    render json: { payload: agents.map { |agent| ai_team_agent_json(agent, Current.account_user) },
                   ai_ready: Crm::AiTeam.provider_for(Current.account).present? }
  end

  def update
    authorize CrmAiTeamAgent, :update?
    return head :not_found unless CrmAiTeamAgent::KINDS.include?(params[:id])

    agent = CrmAiTeamAgent.for(Current.account, params[:id])
    agent.assign_attributes(agent_params)
    agent.autonomy = 'suggest' unless Crm::AiTeam::Catalog.info(agent.kind)[:acts]
    if agent.save
      render json: ai_team_agent_json(agent, Current.account_user)
    else
      render json: { message: agent.errors.full_messages.to_sentence }, status: :unprocessable_content
    end
  end

  private

  def agent_params
    params.permit(:enabled, :autonomy, :daily_limit, :monthly_limit, :business_hours_only)
  end
end
