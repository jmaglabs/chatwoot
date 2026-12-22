# Atendimento: who is handling each active (open or pending) conversation.
#   queue     - waiting for a person: nobody is assigned and no AI answers it
#               (the inbox has no CRM AI agent, the AI passed it on, or the
#               AI cannot answer right now, e.g. no monthly budget), plus every
#               conversation with an AI alert nobody took yet: an open handoff
#               or a case still new (or that asks for attention again), and
#               the open conversations of contacts with the AI blocked.
#               A conversation someone already answered is not here: it comes
#               back when the customer writes (Crm::AiAgents::AnsweredPauses).
#   automatic - nobody is assigned and an AI answers it: a CRM AI agent of the
#               inbox, or another bot (Chatwoot keeps bot conversations pending).
#               Never one with an AI alert to take: that one is in the queue,
#               nor an open one of a contact with the AI blocked.
#   mine      - assigned to the person, plus the AI alerts the person took
#               (a handoff or a case "Assumir"), even of a closed conversation.
# Administrators see every inbox; agents see the inboxes they belong to, less
# what their role does not open. The
# alerts follow Crm::AiAlertScope and only count with their module on.
#
# The conversation of a phone call ("Ligação (Twilio)" inbox) is not work of
# this page by itself: what is left to do is the call to return, in Ligações.
# It shows here only while it has an AI alert (a handoff or a case).
#
# The queue can show one kind only (type):
#   handoff - the AI passed the conversation to people
#   case    - the AI opened a case
#   waiting - waiting for a person, without an AI alert
class Crm::Attendance
  TABS = %w[queue automatic mine].freeze
  QUEUE_TYPES = %w[handoff case waiting].freeze
  ACTIVE_STATUSES = %w[open pending].freeze

  def initialize(account:, user:, administrator:)
    @account = account
    @user = user
    @administrator = administrator
  end

  def visible
    scope = @account.conversations
    return scope if @administrator

    inboxes = @user.inboxes.where(account_id: @account.id).select(:id)
    Conversations::RoleScope.for(@account, @user).apply(scope.where(inbox_id: inboxes))
  end

  def counts
    TABS.index_with { |tab| conversations(tab).count }
  end

  def conversations(tab, type: nil)
    active = Conversations::ChannelRule.without_phone(visible.where(status: ACTIVE_STATUSES), @account)
    case tab
    when 'mine' then active.where(assignee_id: @user.id).or(visible.where(id: taken_alert_conversation_ids))
    when 'automatic' then automatic(active.where(assignee_id: nil)).where.not(id: open_alert_conversation_ids)
    else queue_of(active.where(assignee_id: nil), type)
    end
  end

  # The AI alerts still on each conversation, for its card: the last handoff
  # that keeps the AI paused and the cases not resolved yet.
  def alerts_for(conversation_ids)
    handoffs = paused_handoffs.where(conversation_id: conversation_ids).includes(:crm_ai_agent, :acknowledged_by).recent_first
    cases = unresolved_cases.where(conversation_id: conversation_ids).includes(:crm_ai_agent, :acknowledged_by).order(:created_at, :id)
    { handoffs: handoffs.to_a.uniq(&:conversation_id).index_by(&:conversation_id), cases: cases.to_a.group_by(&:conversation_id) }
  end

  # Inboxes where a CRM AI agent answers first (an inbox with an external
  # bot ignores its CRM agents, as CrmAiAgent.active_for does) and can answer:
  # with AI turned off, no budget or no key of that agent's provider, people must.
  def ai_inbox_ids
    @ai_inbox_ids ||= ai_blocked? ? [] : linked_ai_inbox_ids.select { |id| ready_entry_agent?(id) }
  end

  private

  def alert_scope
    @alert_scope ||= Crm::AiAlertScope.new(@account, @user)
  end

  def paused_handoffs
    return CrmAiHandoff.none unless AccountModules.enabled?(@account, :ai_agents)

    alert_scope.handoffs.paused
  end

  def unresolved_cases
    return SupportCase.none unless AccountModules.enabled?(@account, :support_cases)

    alert_scope.cases.open
  end

  def open_handoff_conversation_ids
    paused_handoffs.where(status: 'open').select(:conversation_id)
  end

  def open_case_conversation_ids
    unresolved_cases.unacknowledged.select(:conversation_id)
  end

  def open_alert_conversation_ids
    @open_alert_conversation_ids ||= open_handoff_conversation_ids.pluck(:conversation_id) | open_case_conversation_ids.pluck(:conversation_id)
  end

  def taken_alert_conversation_ids
    paused_handoffs.where(status: 'acknowledged', acknowledged_by_id: @user.id).pluck(:conversation_id) |
      unresolved_cases.acknowledged.where(acknowledged_by_id: @user.id).pluck(:conversation_id)
  end

  def queue_of(unassigned, type)
    case type
    when 'handoff' then visible.where(id: open_handoff_conversation_ids)
    when 'case' then visible.where(id: open_case_conversation_ids)
    when 'waiting' then queue(unassigned).where.not(id: open_alert_conversation_ids)
    else queue(unassigned).or(visible.where(id: open_alert_conversation_ids))
    end
  end

  def ai_blocked?
    return @ai_blocked if defined?(@ai_blocked)

    # The provider is checked per inbox, by its entry agent.
    @ai_blocked = Crm::Ai::Client.account_blocked_reason(@account, provider_ready: true).present?
  end

  def ready_entry_agent?(inbox_id)
    agent = entry_agents[inbox_id]
    agent.model.present? && ready_providers.include?(agent.provider)
  end

  # inbox id => the agent that answers first there.
  def entry_agents
    @entry_agents ||= begin
      ids = CrmAiAgentInbox.joins(:crm_ai_agent).where(crm_ai_agents: { account_id: @account.id, enabled: true }).pluck(:inbox_id) |
            CrmAiRouterInbox.joins(:crm_ai_router).where(crm_ai_routers: { account_id: @account.id, enabled: true }).pluck(:inbox_id)
      CrmAiAgent.entry_agents(@account.inboxes.where(id: ids).to_a)
    end
  end

  def ready_providers
    @ready_providers ||= Crm::Ai::AccountProvider.ready_providers(@account)
  end

  def linked_ai_inbox_ids
    entry_agents.keys
  end

  # CRM AI inboxes keep new conversations pending for the AI; while it is
  # blocked those wait for a person.
  def blocked_ai_inbox_ids
    linked_ai_inbox_ids - ai_inbox_ids
  end

  def paused_ids
    CrmAiHandoff.paused.where(account_id: @account.id).select(:conversation_id)
  end

  # Contacts the AI never answers (CrmContactAiBlock): in an AI inbox their open
  # conversations wait for a person. Not a handoff: nothing counts as passed on by the AI.
  def ai_blocked_contact_ids
    CrmContactAiBlock.where(account_id: @account.id).select(:contact_id)
  end

  # A pending conversation is with a bot (or a chatbot, which still answers a contact with the AI blocked).
  def automatic(unassigned)
    running = unassigned.where.not(id: paused_ids)
    running.where(inbox_id: ai_inbox_ids).where.not(contact_id: ai_blocked_contact_ids)
           .or(running.where(status: :pending).where.not(inbox_id: blocked_ai_inbox_ids))
  end

  def answered_pause_ids
    @answered_pause_ids ||= Crm::AiAgents::AnsweredPauses.conversation_ids(@account)
  end

  def queue(unassigned)
    unassigned = unassigned.where.not(id: answered_pause_ids)
    waiting = unassigned.where(status: :open).where.not(inbox_id: ai_inbox_ids)
    waiting = waiting.or(unassigned.where(status: :open, contact_id: ai_blocked_contact_ids))
    unassigned.where(id: paused_ids).or(waiting).or(unassigned.where(inbox_id: blocked_ai_inbox_ids))
  end
end
