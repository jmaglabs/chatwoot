class Api::V1::Accounts::Crm::TasksController < Api::V1::Accounts::Crm::BaseController
  requires_account_module :crm_funnels
  include CrmTaskParams

  before_action :funnel
  before_action -> { authorize CrmTask }, except: [:index, :show]
  before_action :fetch_task, only: [:show, :update, :destroy, :move]

  def index
    scope = Crm::Funnels::TaskFilter.new(scope: funnel.tasks, params: params, user: current_user).perform
    params[:stage_id].present? ? load_stage_page(scope) : load_first_pages(scope)
  end

  def show; end

  def create
    stage = funnel.stages.find(params.require(:stage_id))
    @task = funnel.tasks.new(account_id: funnel.account_id, created_by: current_user)
    assign_task_attributes(@task)
    @task.place!(stage, params[:position].to_i)
    render :show, status: :created
  end

  def update
    assign_task_attributes(@task)
    target_stage = funnel.stages.find(params[:stage_id]) if params[:stage_id].present?
    if target_stage && target_stage.id != @task.stage_id
      @task.place!(target_stage, 0)
    else
      @task.save!
    end
    render :show
  end

  def move
    @task.place!(funnel.stages.find(params.require(:stage_id)), params[:position].to_i)
    render :show
  end

  def destroy
    @task.remove!
    head :ok
  end

  private

  def fetch_task
    @task = funnel.tasks.find(params[:id])
  end

  def load_stage_page(scope)
    stage = funnel.stages.find(params[:stage_id])
    @page = [params[:page].to_i, 1].max
    stage_scope = scope.where(stage_id: stage.id)
    @stage_counts = { stage.id => stage_scope.count }
    @tasks = with_card_includes(stage_scope.ordered.offset((@page - 1) * CrmTask::PER_PAGE).limit(CrmTask::PER_PAGE))
  end

  # First page of every column in one query.
  def load_first_pages(scope)
    @page = 1
    @stage_counts = scope.group(:stage_id).count
    ranked = scope.select('crm_tasks.*, ROW_NUMBER() OVER (PARTITION BY crm_tasks.stage_id ORDER BY crm_tasks.position, crm_tasks.id) AS row_number')
    @tasks = with_card_includes(CrmTask.from(ranked, :crm_tasks).where('crm_tasks.row_number <= ?', CrmTask::PER_PAGE).ordered)
  end

  def with_card_includes(relation)
    relation.includes(:conversation, :contact, :created_by, assignee: { avatar_attachment: :blob })
  end
end
