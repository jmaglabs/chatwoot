# Self-learning queue: knowledge, company facts, contact notes and respostas
# rápidas the daily run found in conversations, and text to add to an AI
# agent's instructions, waiting for an administrator. Approve (optionally with
# edited text) creates the knowledge item, the memory or the resposta rápida,
# or appends the text to the agent's instructions; reject keeps it in the
# history. Administrators only.
class Api::V1::Accounts::Crm::KnowledgeSuggestionsController < Api::V1::Accounts::Crm::BaseController
  requires_account_module :ai_agents
  HISTORY_LIMIT = 30

  rescue_from ActiveRecord::RecordInvalid, with: :render_invalid
  before_action :fetch_suggestion, only: %i[approve reject]

  def index
    authorize CrmKnowledgeSuggestion, :index?
    render json: {
      payload: suggestion_scope.pending.recent_first.includes(:source_conversation, :contact, :crm_ai_agent)
                               .map { |item| suggestion_json(item) },
      history: suggestion_scope.reviewed.order(reviewed_at: :desc, id: :desc).limit(HISTORY_LIMIT)
                               .includes(:source_conversation, :contact, :crm_ai_agent, :reviewed_by)
                               .map { |item| suggestion_json(item) },
      meta: { self_learning_enabled: CrmAiSetting.for(Current.account).self_learning_enabled,
              max_title: CrmKnowledgeItem::MAX_TITLE, max_content: CrmKnowledgeItem::MAX_CONTENT,
              max_memory: CrmContactMemory::MAX_CONTENT, max_company_memory: CrmCompanyMemory::MAX_CONTENT,
              max_instruction: CrmKnowledgeSuggestion::MAX_INSTRUCTION,
              max_reply_code: CrmKnowledgeSuggestion::MAX_REPLY_CODE, max_reply: CrmKnowledgeSuggestion::MAX_REPLY,
              ai_blocked: Crm::Ai::Client.account_blocked_reason(Current.account) }
    }
  end

  def approve
    authorize @suggestion
    record = @suggestion.approve!(user: Current.user, title: params[:title], content: params[:content])
    render json: { payload: suggestion_json(@suggestion.reload) }.merge(created_json(record))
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
    item.slice(:id, :kind, :title, :content, :status, :knowledge_item_id, :contact_memory_id, :contact_id, :canned_response_id).merge(
      contact_name: Crm::ContactLabel.for(item.contact),
      created_at: item.created_at.to_i,
      reviewed_at: item.reviewed_at&.to_i,
      reviewed_by: item.reviewed_by&.available_name,
      conversation_display_id: item.source_conversation&.display_id,
      crm_ai_agent: item.crm_ai_agent&.slice(:id, :name)
    )
  end

  def created_json(record)
    case record
    when CrmContactMemory
      { contact_memory: record.slice(:id, :contact_id, :content, :source) }
    when CrmCompanyMemory
      { company_memory: record.slice(:id, :content) }
    when CrmAiAgent
      { crm_ai_agent: record.slice(:id, :name) }
    when CannedResponse
      { canned_response: record.slice(:id, :short_code, :content) }
    else
      { knowledge_item: record.slice(:id, :title, :content, :active, :source).merge(updated_at: record.updated_at.to_i) }
    end
  end

  def render_invalid(exception)
    errors = exception.record.errors
    render json: { message: errors.map(&:message).uniq.join(' '), attributes: errors.attribute_names }, status: :unprocessable_content
  end
end
