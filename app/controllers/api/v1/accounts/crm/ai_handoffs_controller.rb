# Atendimento: conversations the AI agents passed to people.
# Administrators see all; agents see the ones in inboxes they belong to.
# acknowledge ("Assumir") attends an open alert and assigns the conversation to
# the person when nobody has it yet; resolve gives a conversation back to the
# AI: the handoff is released, the assignee removed and the conversation goes
# back to pending. When nothing answers on its own in the inbox any more, the
# alert is closed and the conversation stays open with whoever has it.
#
# From the screen, a conversation where the AI asked for something or was left
# with a doubt only goes back with guidance (at least Guidance::MIN_TEXT
# characters); the others may also go back directly, without a text, and the AI
# answers the next message of the customer. Crm::AiAgents::GiveBack decides,
# inside the conversation lock, since the doubt may come with the screen open.
# With an API access token, guidance stays optional, as before.
#
# resolve with guidance ("Devolver à IA com orientação"): the person also tells
# the AI what to know or do; a private note keeps it and the AI answers the
# customer right away following it (Crm::AiAgents::Guidance). save_to_knowledge
# also suggests it for the knowledge base.
#
# Only once: an alert already given back is not given back again from the screen,
# nor with guidance. A second click neither makes the AI answer twice nor takes
# the conversation from who took it meanwhile.
#
# index with conversation_id (display id): the alerts of one conversation, for
# the notice inside the conversation, with customer_waiting (nothing answered the
# last message of the customer).
class Api::V1::Accounts::Crm::AiHandoffsController < Api::V1::Accounts::Crm::BaseController
  requires_account_module :ai_agents
  LIMIT = 100

  def index
    authorize CrmAiHandoff, :index?
    handoffs = visible_handoffs.where(status: statuses)
    handoffs = handoffs.joins(:conversation).where(conversations: { display_id: params[:conversation_id] }) if params[:conversation_id].present?
    @handoffs = handoffs.includes(:crm_ai_agent, :acknowledged_by, :released_by, conversation: [:inbox, :contact, :assignee])
                        .recent_first.limit(LIMIT).to_a
    @needs_guidance_ids = Crm::AiAgents::GiveBack.needs_guidance_ids(Current.account, @handoffs.map(&:conversation_id).uniq)
  end

  # Counts for the sidebar badge of Atendimento, which has no emails.
  def summary
    authorize CrmAiHandoff, :index?
    counts = alert_scope.attendance_handoffs.paused.group(:status).count
    render json: { open: counts['open'].to_i, acknowledged: counts['acknowledged'].to_i }
  end

  def acknowledge
    @handoff = visible_handoffs.find(params[:id])
    authorize @handoff, :acknowledge?
    return render_error('handoff_released') unless take_conversation

    @handoff.reload
    render :show
  end

  def resolve
    @handoff = visible_handoffs.find(params[:id])
    authorize @handoff, :resolve?
    require_permission!('conversation_assign')
    return render_guidance_problem if guidance_problem

    refusal = give_back_to_ai
    return render_error(refusal) if refusal

    render :show
  end

  private

  def alert_scope
    @alert_scope ||= Crm::AiAlertScope.new(Current.account, current_user)
  end

  def visible_handoffs
    alert_scope.handoffs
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
      assign_to_current_user(conversation) if conversation.inbox.assignable_agents.include?(current_user)
      true
    end
  end

  # Taking a conversation that waits for a person also opens it (Conversations::PendingRule).
  def assign_to_current_user(conversation)
    if Conversations::PendingRule.waiting_to_be_taken?(conversation)
      Conversations::AssignmentService.new(conversation: conversation, assignee_id: current_user.id).perform
    elsif conversation.assignee_id.blank?
      conversation.update!(assignee: current_user)
    end
  end

  def guidance?
    params.key?(:guidance)
  end

  # Only the text; whether it could be left out is seen in the lock (give_back_refusal).
  def guidance_problem
    return unless guidance?

    @guidance_problem ||= Crm::AiAgents::Guidance.problem(params[:guidance], minimum: guidance_minimum)
  end

  def guidance_minimum
    authenticate_by_access_token? ? 1 : Crm::AiAgents::Guidance::MIN_TEXT
  end

  def render_guidance_problem
    render json: { message: I18n.t("crm_ai_agents.errors.#{guidance_problem}", max: Crm::AiAgents::Guidance::MAX_TEXT,
                                                                               min: Crm::AiAgents::Guidance::MIN_TEXT) },
           status: :unprocessable_content
  end

  def render_error(key)
    render json: { message: I18n.t("crm_ai_agents.errors.#{key}") }, status: :unprocessable_content
  end

  # nil once given back, else the key of the error that kept it with the team.
  def give_back_to_ai
    conversation = @handoff.conversation
    refusal = conversation.with_lock do
      (owner_refusal(conversation) || taken_refusal(conversation) || give_back_refusal(conversation)).tap { |key| release(conversation) if key.nil? }
    end
    @handoff.reload
    refusal
  end

  # Inside the lock, so it sees what changed since the screen was opened.
  def give_back_refusal(conversation)
    return if !guidance? && authenticate_by_access_token?
    return 'handoff_released' if @handoff.reload.status == 'released'
    return CrmContactAiBlock::CODE if Crm::AiAgents.contact_ai_blocked?(conversation)

    'guidance_needed' if !guidance? && Crm::AiAgents::GiveBack.needs_guidance?(conversation)
  end

  # Giving it back leaves it with nobody: with "Só o atribuído responde", only the responsible person
  # and administrators do it (Conversations::ReplyRule).
  def owner_refusal(conversation)
    return unless conversation.inbox.active_bot?

    'give_back_refused' unless Conversations::ReplyRule.new(conversation: conversation, user: current_user).manages?
  end

  def taken_refusal(conversation)
    'conversation_taken' if Crm::AiAgents::GiveBack.taken?(conversation)
  end

  def release(conversation)
    CrmAiHandoff.paused.where(conversation_id: conversation.id).find_each { |handoff| handoff.release!(current_user) }
    if conversation.inbox.active_bot?
      conversation.update!(assignee_id: nil)
      # Never one a person took: taken_refusal comes before, in the same lock.
      conversation.return_to_pending! if conversation.open?
    end
    @guidance = guide(conversation) if guidance?
  end

  # When nothing answers in the inbox any more, the note stays and the AI does not answer (Crm::AiAgents::GuidedReply).
  def guide(conversation)
    Crm::AiAgents::Guidance.new(conversation: conversation, user: current_user, text: params[:guidance],
                                save_to_knowledge: params[:save_to_knowledge]).perform
  end
end
