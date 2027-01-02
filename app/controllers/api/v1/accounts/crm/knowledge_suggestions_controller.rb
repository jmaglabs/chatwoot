# Self-learning queue: knowledge, company facts, contact notes and respostas
# rápidas the daily run found in conversations, and text to add to an AI
# agent's instructions, waiting for an administrator. Approve (optionally with
# edited text) creates the knowledge item, the memory or the resposta rápida,
# or appends the text to the agent's instructions; reject keeps it in the
# history. The queue has no ceiling: index lists PAGE pending ones, the newest
# first, and before: (the last id listed) gives the next ones; bulk_review
# approves or rejects several at once, as they are. Administrators only.
class Api::V1::Accounts::Crm::KnowledgeSuggestionsController < Api::V1::Accounts::Crm::BaseController
  # The Cérebro belongs to every system of the account: its own permission still decides who gets in,
  # and who is not in the Chat reviews only what goes to the Cérebro (CrmKnowledgeSuggestion.within_reach_of).
  account_system :any
  requires_account_module :ai_agents
  HISTORY_LIMIT = 30
  PAGE = 50
  BULK_LIMIT = 50

  rescue_from ActiveRecord::RecordInvalid, with: :render_invalid
  before_action :fetch_suggestion, only: %i[approve reject]

  def index
    authorize CrmKnowledgeSuggestion, :index?
    render json: {
      payload: pending_page.map { |item| suggestion_json(item) },
      history: suggestion_scope.reviewed.order(reviewed_at: :desc, id: :desc).limit(HISTORY_LIMIT)
                               .includes(:source_conversation, :contact, :crm_ai_agent, :reviewed_by)
                               .map { |item| suggestion_json(item) },
      meta: { pending: suggestion_scope.pending.count, page: PAGE, bulk_limit: BULK_LIMIT,
              self_learning_enabled: CrmAiSetting.for(Current.account).self_learning_enabled,
              max_title: CrmKnowledgeItem::MAX_TITLE, max_content: CrmKnowledgeItem::MAX_CONTENT,
              max_memory: CrmContactMemory::MAX_CONTENT, max_company_memory: CrmCompanyMemory::MAX_CONTENT,
              max_instruction: CrmKnowledgeSuggestion::MAX_INSTRUCTION,
              max_reply_code: CrmKnowledgeSuggestion::MAX_REPLY_CODE, max_reply: CrmKnowledgeSuggestion::MAX_REPLY,
              ai_blocked: Crm::AiTeam.blocked_reason(Current.account) }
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

  # Params: review ('approve' or 'reject') and ids (up to BULK_LIMIT). Each one is reviewed on
  # its own: one that cannot be (a limit reached, already reviewed) goes to
  # failed with the reason and does not stop the others. gone: it left the queue.
  def bulk_review
    authorize CrmKnowledgeSuggestion, :bulk_review?
    return render_bulk_error unless %w[approve reject].include?(params[:review]) && bulk_ids.size.between?(1, BULK_LIMIT)

    review_all
    render json: @bulk.merge(meta: { pending: suggestion_scope.pending.count })
  end

  private

  def pending_page
    scope = suggestion_scope.pending.order(id: :desc).limit(PAGE).includes(:source_conversation, :contact, :crm_ai_agent)
    params[:before].present? ? scope.where(id: ...params[:before].to_i) : scope
  end

  def bulk_ids
    @bulk_ids ||= Array(params.permit(ids: [])[:ids]).map(&:to_i).uniq
  end

  def review_all
    @bulk = { payload: [], failed: [], knowledge_items: [] }
    found = suggestion_scope.where(id: bulk_ids).index_by(&:id)
    bulk_ids.each { |id| found[id] ? review_one(found[id]) : fail_one(id, bulk_text(:not_found), gone: true) }
  end

  def review_one(suggestion)
    record = suggestion.public_send(params[:review] == 'approve' ? :approve! : :reject!, user: Current.user)
    @bulk[:payload] << suggestion_json(suggestion.reload)
    @bulk[:knowledge_items] << created_json(record)[:knowledge_item] if record.is_a?(CrmKnowledgeItem)
  rescue ActiveRecord::RecordInvalid => e
    errors = e.record.errors
    fail_one(suggestion.id, errors.map(&:message).uniq.join(' '), gone: errors.include?(:status))
  rescue ActiveRecord::RecordNotFound
    fail_one(suggestion.id, bulk_text(:not_found), gone: true)
  end

  def fail_one(id, message, gone:)
    @bulk[:failed] << { id: id, message: message, gone: gone }
  end

  def bulk_text(key)
    CrmKnowledgeSuggestion.error_text(key, max: BULK_LIMIT)
  end

  def render_bulk_error
    render json: { message: bulk_text(:bulk_invalid) }, status: :unprocessable_content
  end

  def suggestion_scope
    CrmKnowledgeSuggestion.where(account_id: Current.account.id).within_reach_of(Current.account_user)
  end

  def fetch_suggestion
    @suggestion = suggestion_scope.find(params[:id])
  end

  def suggestion_json(item)
    item.slice(:id, :kind, :title, :content, :status, :knowledge_item_id, :contact_memory_id, :canned_response_id).merge(
      created_at: item.created_at.to_i,
      reviewed_at: item.reviewed_at&.to_i,
      reviewed_by: item.reviewed_by&.available_name,
      crm_ai_agent: item.crm_ai_agent&.slice(:id, :name),
      **source_json(item)
    )
  end

  # Where it came from is of the Chat: who is not in it reads the suggestion without the contact and the conversation.
  def source_json(item)
    return { contact_id: nil, contact_name: nil, conversation_display_id: nil } unless Current.account_user.system?(AccountSystems::CHAT)

    { contact_id: item.contact_id, contact_name: Crm::ContactLabel.for(item.contact),
      conversation_display_id: item.source_conversation&.display_id }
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
