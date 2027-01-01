# "Entregas": the work asked to the AI agents and what they handed in, for who
# manages the AI agents.
#
#   GET    /crm/ai_deliveries?page=   -> { payload, meta }
#   DELETE /crm/ai_deliveries/:id
#   POST   /crm/ai_deliveries/:id/retry -> writes a failed one again
class Api::V1::Accounts::Crm::AiDeliveriesController < Api::V1::Accounts::Crm::BaseController
  PER_PAGE = 20

  requires_account_module :ai_agents

  before_action -> { authorize CrmAiAgent, :create? }
  before_action :set_delivery, only: [:destroy, :retry]

  def index
    render json: { payload: deliveries.recent_first.offset((page - 1) * PER_PAGE).limit(PER_PAGE).map { |item| delivery_json(item) },
                   meta: meta }
  end

  def destroy
    @delivery.destroy!
    head :ok
  end

  def retry
    return render json: { message: I18n.t('crm_ai_routines.errors.not_failed') }, status: :unprocessable_content unless @delivery.status == 'failed'

    @delivery.retry!
    render json: delivery_json(@delivery)
  end

  private

  def deliveries
    CrmAiDelivery.where(account_id: Current.account.id)
  end

  def set_delivery
    @delivery = deliveries.find(params[:id])
  end

  def page
    [params[:page].to_i, 1].max
  end

  # spent_cents and budget_cents: all the AI of the account this month (USD cents).
  def meta
    budget = Crm::Ai::Budget.new(Current.account)
    { count: deliveries.count, page: page, per_page: PER_PAGE,
      deliveries_cents: deliveries.where(created_at: budget.month_range).sum(:cost_cents).to_f,
      spent_cents: budget.spent_this_month_cents.to_f, budget_cents: budget.budget_cents,
      general_agent_on: CrmAiTeamAgent.for(Current.account, Crm::AiTeam::Agents::Coordinator::KIND).enabled? }
  end

  def delivery_json(delivery)
    { id: delivery.id, agent_id: delivery.agent_id, agent_name: delivery.agent_name, title: delivery.title,
      request: delivery.request, content: delivery.content, status: delivery.status, error_code: delivery.error_code,
      cost_cents: delivery.cost_cents.to_f, routine_id: delivery.routine_id, created_at: delivery.created_at.to_i,
      finished_at: delivery.finished_at&.to_i }
  end
end
