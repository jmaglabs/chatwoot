# Memory of a contact: notes the CRM AI uses in that contact's conversations
# (Crm::Ai::Context), of the team and of the AI itself. Who sees the contact reads
# them; who edits it adds, changes and removes them (a note of the AI that is changed becomes of the team).
class Api::V1::Accounts::Crm::ContactMemoriesController < Api::V1::Accounts::Crm::BaseController
  requires_account_module :ai_agents
  rescue_from ActiveRecord::RecordInvalid, with: :render_memory_invalid
  before_action :fetch_contact
  before_action :fetch_memory, only: %i[update destroy]

  def index
    authorize CrmContactMemory, :index?
    render json: {
      payload: memory_scope.oldest_first.includes(:created_by, source_conversation: :inbox).map { |memory| memory_json(memory) },
      meta: { max_content: CrmContactMemory::MAX_CONTENT, max_items: CrmContactMemory::MAX_PER_CONTACT,
              max_ai_items: CrmContactMemory::MAX_AI_PER_CONTACT }
    }
  end

  def create
    authorize CrmContactMemory, :create?
    memory = memory_scope.create!(content: params[:content], account: Current.account, source: 'manual', created_by: Current.user)
    render json: { payload: memory_json(memory) }, status: :created
  end

  def update
    authorize @memory
    @memory.taken_over_by(Current.user).update!(content: params[:content])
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
    memory.slice(:id, :content, :source, :kind).merge(created_at: memory.created_at.to_i, updated_at: memory.updated_at.to_i,
                                                      created_by: memory.created_by&.name, channel: channel_of(memory))
  end

  # The channel of the conversation the note came from, never its name or number.
  def channel_of(memory)
    memory.source_conversation&.inbox&.channel_type
  end

  def render_memory_invalid(exception)
    errors = exception.record.errors
    render json: { message: errors.map(&:message).uniq.join(' '), attributes: errors.attribute_names }, status: :unprocessable_content
  end
end
