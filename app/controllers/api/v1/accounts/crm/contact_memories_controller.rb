# Memory of a contact: notes the CRM AI uses in that contact's conversations
# (Crm::Ai::Context). Who sees the contact reads them; who edits it adds and
# removes them.
class Api::V1::Accounts::Crm::ContactMemoriesController < Api::V1::Accounts::Crm::BaseController
  requires_account_module :ai_agents
  rescue_from ActiveRecord::RecordInvalid, with: :render_memory_invalid
  before_action :fetch_contact
  before_action :fetch_memory, only: %i[update destroy]

  def index
    authorize CrmContactMemory, :index?
    render json: {
      payload: memory_scope.oldest_first.includes(:created_by).map { |memory| memory_json(memory) },
      meta: { max_content: CrmContactMemory::MAX_CONTENT, max_items: CrmContactMemory::MAX_PER_CONTACT }
    }
  end

  def create
    authorize CrmContactMemory, :create?
    memory = memory_scope.create!(content: params[:content], account: Current.account, source: 'manual', created_by: Current.user)
    render json: { payload: memory_json(memory) }, status: :created
  end

  def update
    authorize @memory
    @memory.update!(content: params[:content])
    render json: { payload: memory_json(@memory) }
  end

  def destroy
    authorize @memory
    @memory.destroy!
    head :no_content
  end

  private

  def fetch_contact
    @contact = Current.account.contacts.find(params.require(:contact_id))
    authorize @contact, request.get? ? :show? : :update?
  end

  def memory_scope
    CrmContactMemory.where(account_id: Current.account.id, contact_id: @contact.id)
  end

  def fetch_memory
    @memory = memory_scope.find(params[:id])
  end

  def memory_json(memory)
    memory.slice(:id, :content, :source).merge(created_at: memory.created_at.to_i, created_by: memory.created_by&.name)
  end

  def render_memory_invalid(exception)
    errors = exception.record.errors
    render json: { message: errors.map(&:message).uniq.join(' '), attributes: errors.attribute_names }, status: :unprocessable_content
  end
end
