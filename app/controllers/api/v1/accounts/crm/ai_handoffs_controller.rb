# Central de alertas: conversations the AI agents passed to people.
# Administrators see all; agents see the ones in inboxes they belong to.
# acknowledge ("Assumir") attends an open alert and assigns the conversation to
# the person when nobody has it yet; resolve gives a conversation back to the
# AI: the handoff is released, the assignee removed and the conversation goes
# back to pending. When nothing answers on its own in the inbox any more, the
# alert is closed and the conversation stays open with whoever has it.
class Api::V1::Accounts::Crm::AiHandoffsController < Api::V1::Accounts::Crm::BaseController
  requires_account_module :ai_agents
  LIMIT = 100

  def index
    authorize CrmAiHandoff, :index?
    @handoffs = visible_handoffs.where(status: statuses)
                                .includes(:crm_ai_agent, :acknowledged_by, :released_by, conversation: [:inbox, :contact, :assignee])
                                .recent_first.limit(LIMIT)
  end

  # Counts for the sidebar badge and the page tabs.
  def summary
    authorize CrmAiHandoff, :index?
    counts = visible_handoffs.paused.group(:status).count
    render json: { open: counts['open'].to_i, acknowledged: counts['acknowledged'].to_i }
  end

  def acknowledge
    @handoff = visible_handoffs.find(params[:id])
    authorize @handoff, :acknowledge?
    return render_already_released unless take_conversation

    render :show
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

  # A handoff given back to the AI meanwhile is not taken: assigning the
  # conversation then would leave the AI silent with no open alert.
  def take_conversation
    conversation = @handoff.conversation
    conversation.with_lock do
      next false if @handoff.reload.status == 'released'

      @handoff.acknowledge!(current_user)
      conversation.update!(assignee: current_user) if conversation.assignee_id.blank? && conversation.inbox.assignable_agents.include?(current_user)
      true
    end
  end

  def render_already_released
    render json: { message: I18n.t('crm_ai_agents.errors.handoff_released') }, status: :unprocessable_content
  end

  def give_back_to_ai
    conversation = @handoff.conversation
    conversation.with_lock do
      CrmAiHandoff.paused.where(conversation_id: conversation.id).find_each { |handoff| handoff.release!(current_user) }
      next unless conversation.inbox.active_bot?

      conversation.update!(assignee_id: nil)
      conversation.pending! if conversation.open?
    end
    @handoff.reload
  end
end
