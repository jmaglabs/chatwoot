# Self-learning queue: knowledge the daily run found in conversations, waiting
# for an administrator. Approve (optionally with edited text) creates a
# knowledge item; reject keeps it in the history. Administrators only.
class Api::V1::Accounts::Crm::KnowledgeSuggestionsController < Api::V1::Accounts::Crm::BaseController
  HISTORY_LIMIT = 30

  rescue_from ActiveRecord::RecordInvalid, with: :render_invalid
  before_action :fetch_suggestion, only: %i[approve reject]

  def index
    authorize CrmKnowledgeSuggestion, :index?
    render json: {
      payload: suggestion_scope.pending.recent_first.includes(:source_conversation).map { |item| suggestion_json(item) },
      history: suggestion_scope.reviewed.order(reviewed_at: :desc, id: :desc).limit(HISTORY_LIMIT)
                               .includes(:source_conversation, :reviewed_by).map { |item| suggestion_json(item) },
      meta: { self_learning_enabled: CrmAiSetting.for(Current.account).self_learning_enabled,
              max_title: CrmKnowledgeItem::MAX_TITLE, max_content: CrmKnowledgeItem::MAX_CONTENT }
    }
  end

  def approve
    authorize @suggestion
    item = @suggestion.approve!(user: Current.user, title: params[:title], content: params[:content])
    render json: { payload: suggestion_json(@suggestion.reload),
                   knowledge_item: item.slice(:id, :title, :content, :active, :source).merge(updated_at: item.updated_at.to_i) }
  end

  def reject
    authorize @suggestion
    @suggestion.reject!(user: Current.user)
    render json: { payload: suggestion_json(@suggestion) }
  end

  private

  def suggestion_scope
    CrmKnowledgeSuggestion.where(account_id: Current.account.id)
  end

  def fetch_suggestion
    @suggestion = suggestion_scope.find(params[:id])
  end

  def suggestion_json(item)
    item.slice(:id, :title, :content, :status, :knowledge_item_id).merge(
      created_at: item.created_at.to_i,
      reviewed_at: item.reviewed_at&.to_i,
      reviewed_by: item.reviewed_by&.available_name,
      conversation_display_id: item.source_conversation&.display_id
    )
  end

  def render_invalid(exception)
    errors = exception.record.errors
    render json: { message: errors.map(&:message).uniq.join(' '), attributes: errors.attribute_names }, status: :unprocessable_content
  end
end
