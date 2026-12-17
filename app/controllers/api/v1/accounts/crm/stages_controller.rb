class Api::V1::Accounts::Crm::StagesController < Api::V1::Accounts::Crm::BaseController
  requires_account_module :crm_funnels
  before_action :authorize_funnel_management, except: [:index]
  before_action :fetch_stage, only: [:update, :destroy]

  def index
    @stages = funnel.stages
  end

  def create
    @stage = funnel.stages.create!(stage_params.merge(account_id: funnel.account_id))
    render :show, status: :created
  end

  def update
    @stage.update!(stage_params)
    render :show
  end

  def destroy
    move_to = funnel.stages.find_by(id: params[:move_to_stage_id]) if params[:move_to_stage_id].present?
    Crm::Funnels::StageRemover.new(stage: @stage, move_to_stage: move_to).perform
    head :ok
  rescue Crm::Funnels::StageRemover::Error => e
    render_crm_error(e.message)
  end

  def reorder
    stage_ids = Array(params[:stage_ids]).map(&:to_i)
    reordered = funnel.with_lock do
      next false unless stage_ids.sort == funnel.stages.pluck(:id).sort

      CrmFunnelStage.where(id: stage_ids).update_all(['position = array_position(ARRAY[?]::bigint[], id) - 1', stage_ids]) # rubocop:disable Rails/SkipsModelValidations
      true
    end
    return render_crm_error(:reorder_invalid) unless reordered

    @stages = funnel.stages.reload
    render :index
  end

  private

  def fetch_stage
    @stage = funnel.stages.find(params[:id])
  end

  def stage_params
    params.permit(:name, :color, :kind, :meaning, :ai_description)
  end
end
