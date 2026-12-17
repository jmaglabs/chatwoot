# "Suggest reply" for the human agent: a draft for the reply editor, never sent.
#   GET  /crm/ai_reply_suggestion  whether a suggestion can be asked now (AI on, budget and provider set)
#   POST /crm/ai_reply_suggestion  { conversation_id: display_id } -> { content }
# Any agent who can see the conversation may ask. Blocked or failed calls answer
# 422 with the reason code, so the editor can say why.
class Api::V1::Accounts::Crm::AiReplySuggestionsController < Api::V1::Accounts::Crm::BaseController
  requires_account_module :ai_agents
  def show
    reason = Crm::Ai::ReplySuggestion.blocked_reason(Current.account)
    render json: { available: reason.nil?, reason: reason }
  end

  def create
    conversation = Current.account.conversations.find_by!(display_id: params.require(:conversation_id))
    authorize conversation, :show?

    result = Crm::Ai::ReplySuggestion.new(conversation: conversation, user: Current.user).perform
    if result.ok?
      render json: { content: result.content }
    else
      render json: { error: result.blocked? ? 'blocked' : 'failed', reason: result.blocked_reason || result.error_code },
             status: :unprocessable_content
    end
  end
end
