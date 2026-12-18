# Knowledge base of the account, read by every CRM AI agent and by "Sugerir
# resposta" (Crm::Ai::Context). Administrators only.
class Api::V1::Accounts::Crm::KnowledgeItemsController < Api::V1::Accounts::Crm::BaseController
  requires_account_module :ai_agents
  rescue_from ActiveRecord::RecordInvalid, with: :render_item_invalid
  before_action :fetch_item, only: %i[update destroy]

  def index
    authorize CrmKnowledgeItem, :index?
    render json: {
      payload: item_scope.includes(:mcp_access, :replaces).recent_first.map { |item| item_json(item) },
      meta: { max_title: CrmKnowledgeItem::MAX_TITLE, max_content: CrmKnowledgeItem::MAX_CONTENT,
              max_items: CrmKnowledgeItem::MAX_PER_ACCOUNT }
    }
  end

  def create
    authorize CrmKnowledgeItem, :create?
    item = item_scope.create!(item_params.merge(source: 'manual', created_by: Current.user, updated_by: Current.user))
    render json: { payload: item_json(item) }, status: :created
  end

  def update
    authorize @item
    @item.update!(item_params.merge(updated_by: Current.user))
    render json: { payload: item_json(@item) }
  end

  def destroy
    authorize @item
    @item.destroy!
    head :no_content
  end

  private

  def item_scope
    CrmKnowledgeItem.where(account_id: Current.account.id)
  end

  def fetch_item
    @item = item_scope.find(params[:id])
  end

  def item_params
    params.permit(:title, :content, :active)
  end

  def item_json(item)
    item.slice(:id, :title, :content, :active, :source).merge(updated_at: item.updated_at.to_i, mcp_access_name: item.mcp_access&.name,
                                                              replaces_title: item.replaces&.title)
  end

  def render_item_invalid(exception)
    errors = exception.record.errors
    render json: { message: errors.map(&:message).uniq.join(' '), attributes: errors.attribute_names }, status: :unprocessable_content
  end
end
