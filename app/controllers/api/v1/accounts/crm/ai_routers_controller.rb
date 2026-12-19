# Routers: which AI agent answers each subject (CrmAiRouter). Administrators
# only. The inboxes of a router are chosen in the settings of each inbox
# (Inboxes::AiAgentsController). Changes take effect right away.
#
#   intents: the whole list, in order; one that is left out is deleted.
#            stage_id (optional): destination stage of the card
#   POST /ai_routers/test  sorts `message` with what is on the screen, saved or
#                          not (id: of a saved one); sends and writes nothing
class Api::V1::Accounts::Crm::AiRoutersController < Api::V1::Accounts::Crm::BaseController
  include CrmAiAgentErrors

  requires_account_module :ai_agents
  PERMITTED = %i[name enabled provider model min_confidence context_messages fallback_agent_id switch_message].freeze

  before_action :fetch_router, only: %i[show update destroy]

  def index
    authorize CrmAiRouter, :index?
    @routers = router_scope.order(:name, :id)
  end

  def show
    authorize @router
  end

  def create
    authorize CrmAiRouter, :create?
    @router = CrmAiRouter.new(account: Current.account)
    assign_config
    save_router(:created)
  end

  def update
    authorize @router
    assign_config
    save_router(:ok)
    @router.release_inboxes
  end

  def destroy
    authorize @router
    @router.destroy!
    head :no_content
  end

  def test
    authorize CrmAiRouter, :update?
    @router = params[:id].present? ? router_scope.find(params[:id]) : CrmAiRouter.new(account: Current.account)
    assign_config
    raise ActiveRecord::RecordInvalid, @router unless @router.valid?

    problem = test_problem
    return render json: { message: CrmAiRouter.error_text(problem) }, status: :unprocessable_entity if problem

    render json: { payload: Crm::AiAgents::RouterTest.new(@router, params[:message]).perform }
  end

  private

  def router_scope
    CrmAiRouter.where(account_id: Current.account.id).includes(:fallback_agent, :inboxes, intents: [:crm_ai_agent, { destination_stage: :funnel }])
  end

  def fetch_router
    @router = router_scope.find(params[:id])
  end

  def assign_config
    @router.assign_attributes(params.permit(*PERMITTED))
    rows = params.permit(intents: [:id, :name, :agent_id, :description, :stage_id, { examples: [] }])[:intents]
    assign_intents(rows) unless rows.nil?
  end

  def assign_intents(rows)
    old = @router.intents.index_by(&:id)
    rows.each_with_index do |row, position|
      intent = old.delete(row[:id].to_i) || @router.intents.build
      intent.assign_attributes(name: row[:name], crm_ai_agent_id: row[:agent_id], description: row[:description],
                               examples: row[:examples] || [], crm_funnel_stage_id: row[:stage_id].presence, position: position)
    end
    old.each_value(&:mark_for_destruction)
  end

  def save_router(status)
    @router.save!
    @router = router_scope.find(@router.id)
    render :show, status: status
  end

  def test_problem
    return :test_message_blank if params[:message].to_s.strip.blank?

    :intents_blank if @router.intents.reject(&:marked_for_destruction?).empty?
  end
end
