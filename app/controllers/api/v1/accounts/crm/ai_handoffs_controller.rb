# Conversations the AI agents passed to people. Administrators see all; agents
# see the ones in inboxes they belong to. resolve gives a conversation back to
# the AI: the handoff is released, the assignee removed and the conversation
# goes back to pending.
class Api::V1::Accounts::Crm::AiHandoffsController < Api::V1::Accounts::Crm::BaseController
  LIMIT = 100

  def index
    authorize CrmAiHandoff, :index?
    @handoffs = visible_handoffs.where(status: statuses).includes(:crm_ai_agent, conversation: [:inbox, :contact, :assignee])
                                .recent_first.limit(LIMIT)
  end

  def resolve
    @handoff = visible_handoffs.find(params[:id])
    authorize @handoff, :resolve?
    give_back_to_ai
    render :show
  end

  private

  def visible_handoffs
    scope = CrmAiHandoff.where(account_id: Current.account.id)
    return scope if Current.account_user.administrator?

    scope.joins(:conversation).where(conversations: { inbox_id: current_user.inboxes.where(account_id: Current.account.id).select(:id) })
  end

  def statuses
    requested = Array(params[:status].presence || CrmAiHandoff::PAUSED_STATUSES).map(&:to_s)
    requested & CrmAiHandoff::STATUSES
  end

  def give_back_to_ai
    conversation = @handoff.conversation
    conversation.with_lock do
      CrmAiHandoff.paused.where(conversation_id: conversation.id).find_each { |handoff| handoff.release!(current_user) }
      conversation.update!(assignee_id: nil)
      conversation.pending! if conversation.open?
    end
    @handoff.reload
  end
end
