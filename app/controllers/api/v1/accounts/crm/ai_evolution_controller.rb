# Evolução da IA (read only): where the AI agents failed and how they compare
# with the previous period. `days` is 7, 30 or 90 (anything else means 30).
class Api::V1::Accounts::Crm::AiEvolutionController < Api::V1::Accounts::Crm::BaseController
  requires_account_module :ai_agents
  def show
    authorize :crm_ai_evolution, :show?
    @summary = Crm::Ai::Evolution.new(Current.account, days: params[:days]).summary
  end
end
