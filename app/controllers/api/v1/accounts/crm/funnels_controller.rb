class Api::V1::Accounts::Crm::FunnelsController < Api::V1::Accounts::Crm::BaseController
  requires_account_module :crm_funnels
  before_action :fetch_funnel, only: [:show, :update, :destroy]

  def index
    @funnels = visible_funnels.includes(:stages, :funnel_members, :funnel_inboxes).order(:name, :id).to_a
    tasks = CrmTask.where(funnel_id: @funnels.map(&:id))
    @task_counts = tasks.group(:funnel_id).count
    @open_task_counts = tasks.open_tasks.group(:funnel_id).count
  end

  def show; end

  def create
    authorize CrmFunnel
    @funnel = Crm::Funnels::TemplateBuilder.new(
      account: Current.account, name: params[:name], description: params[:description], template: params[:template]
    ).perform
    render :show, status: :created
  end

  def update
    authorize @funnel
    @funnel.update!(funnel_params)
    render :show
  end

  def destroy
    authorize @funnel
    @funnel.destroy!
    head :ok
  end

  private

  def fetch_funnel
    @funnel = visible_funnels.find(params[:id])
  end

  # event_routes replaces the whole map { event => stage id }; a blank stage
  # means "do nothing". Unknown events and stages are refused by the model.
  def funnel_params
    params.permit(:name, :description, *CrmFunnel::AUTOMATION_FLAGS, event_routes: {})
  end
end
