# Company memory: the short facts every AI agent of the account knows
# (Crm::Ai::CompanyFacts). Administrators only.
class Api::V1::Accounts::Crm::CompanyMemoriesController < Api::V1::Accounts::Crm::BaseController
  # The Cérebro belongs to every system of the account: its own permission still decides who gets in.
  account_system :any
  requires_account_module :ai_agents
  rescue_from ActiveRecord::RecordInvalid, with: :render_memory_invalid
  before_action :fetch_memory, only: %i[update destroy]

  def index
    authorize CrmCompanyMemory, :index?
    render json: {
      payload: memory_scope.includes(:updated_by).oldest_first.map { |memory| memory_json(memory) },
      meta: { max_content: CrmCompanyMemory::MAX_CONTENT, max_items: CrmCompanyMemory::MAX_PER_ACCOUNT }
    }
  end

  def create
    authorize CrmCompanyMemory, :create?
    memory = memory_scope.create!(memory_params.merge(source: 'manual', created_by: Current.user, updated_by: Current.user))
    render json: { payload: memory_json(memory) }, status: :created
  end

  def update
    authorize @memory
    @memory.update!(memory_params.merge(updated_by: Current.user))
    render json: { payload: memory_json(@memory) }
  end

  def destroy
    authorize @memory
    @memory.destroy!
    head :no_content
  end

  private

  def memory_scope
    CrmCompanyMemory.where(account: Current.account)
  end

  def fetch_memory
    @memory = memory_scope.find(params[:id])
  end

  def memory_params
    params.permit(:content, :active, :valid_until, :subject)
  end

  def memory_json(memory)
    memory.slice(:id, :content, :active, :source, :valid_until, :subject).merge(
      expired: memory.expired?, updated_at: memory.updated_at.to_i, updated_by: memory.updated_by&.available_name
    )
  end

  def render_memory_invalid(exception)
    errors = exception.record.errors
    render json: { message: errors.map(&:message).uniq.join(' '), attributes: errors.attribute_names }, status: :unprocessable_content
  end
end
