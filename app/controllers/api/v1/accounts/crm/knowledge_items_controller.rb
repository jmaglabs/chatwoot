# Knowledge base of the account, read by the CRM AI agents and by "Sugerir
# resposta" (Crm::Ai::Context). Administrators only.
class Api::V1::Accounts::Crm::KnowledgeItemsController < Api::V1::Accounts::Crm::BaseController
  # The Cérebro belongs to every system of the account: its own permission still decides who gets in.
  account_system :any
  requires_account_module :ai_agents
  rescue_from ActiveRecord::RecordInvalid, with: :render_item_invalid
  before_action :fetch_item, only: %i[update destroy]

  def index
    authorize CrmKnowledgeItem, :index?
    render json: {
      payload: item_scope.includes(:crm_ai_agent, :mcp_access, :replaces).recent_first.map { |item| item_json(item) },
      meta: { max_title: CrmKnowledgeItem::MAX_TITLE, max_content: CrmKnowledgeItem::MAX_CONTENT,
              max_items: CrmKnowledgeItem::MAX_PER_ACCOUNT, unfiled: unfiled.sum(&:count),
              ai_blocked: Crm::AiTeam.blocked_reason(Current.account)&.to_s }
    }
  end

  def create
    authorize CrmKnowledgeItem, :create?
    item = item_scope.create!(item_params.merge(source: 'manual', created_by: Current.user, updated_by: Current.user))
    render json: { payload: item_json(item) }, status: :created
  end

  def update
    authorize @item
    @item.with_lock do
      next render_changed if changed_since_read?

      @item.update!(item_params.merge(updated_by: Current.user))
      render json: { payload: item_json(@item.reload) }
    end
  end

  # The AI files by subject what nobody filed yet (articles and facts of the company), when a person asks.
  def organize
    authorize CrmKnowledgeItem, :organize?
    blocked = Crm::AiTeam.blocked_reason(Current.account)
    if blocked
      key = blocked == :over_budget ? 'ai_over_budget' : 'ai_required'
      return render json: { message: I18n.t("crm_knowledge.errors.#{key}") }, status: :unprocessable_content
    end

    items, memories = unfiled
    ids = [items.ids, memories.ids]
    Crm::Knowledge::SubjectsJob.perform_later(Current.account.id, *ids) if ids.any?(&:present?)
    render json: { payload: { count: ids.sum(&:size) } }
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

  def unfiled
    Crm::Knowledge::SubjectFiler.unfiled(Current.account)
  end

  def fetch_item
    @item = item_scope.find(params[:id])
  end

  def item_params
    params.permit(:title, :content, :active, :subject)
  end

  # An external AI can still change what waits here, and a person the article it replaces: what goes
  # to the customers has to be what the administrator read.
  def changed_since_read?
    @item.waiting_review? && ActiveModel::Type::Boolean.new.cast(params[:active]) && params[:revision] != @item.review_revision
  end

  def render_changed
    render json: { message: I18n.t('crm_knowledge.errors.changed_since_read') }, status: :conflict
  end

  def item_json(item)
    # With an agent, only that agent reads it.
    item.slice(:id, :title, :content, :active, :source, :subject, :crm_ai_agent_id, :file_name).merge(
      crm_ai_agent_name: item.crm_ai_agent&.name, updated_at: item.updated_at.to_i, mcp_access_name: item.mcp_access&.name,
      replaces_title: item.replaces&.title, replaces_changed: item.replaced_changed?,
      revision: (item.review_revision if item.waiting_review?)
    )
  end

  def render_item_invalid(exception)
    errors = exception.record.errors
    render json: { message: errors.map(&:message).uniq.join(' '), attributes: errors.attribute_names }, status: :unprocessable_content
  end
end
