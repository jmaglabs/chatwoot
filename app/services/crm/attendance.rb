# Atendimento: who is handling each active (open or pending) conversation. Each
# one is in one tab. The exceptions are the AI's requests: one about a
# conversation a person already has is in "Aguardando orientação" and with the
# person, and whoever took a case has it also while the AI answers the rest.
#   queue     - "Fila": nobody has it, neither the AI nor a person. The inbox has
#               no CRM AI agent, the AI cannot answer right now (e.g. no monthly
#               budget), the contact has the AI blocked, the AI never took what the
#               customer wrote (Crm::AiAgents::MissedMessages: it came before
#               the AI was put in the inbox), or it was passed to the team and
#               nobody took it. With "Conversa nova nasce pendente",
#               also every pending one that neither the AI nor a bot answers,
#               until a person takes it. One whose person left it, or that was
#               answered from the phone, is here too: no active conversation is
#               out of every tab.
#   guidance  - "Aguardando orientação": the AI asked for a person and nobody
#               attended it yet: an open handoff, or a case still new (or that
#               asks for attention again). type narrows it to handoff or case.
#   automatic - "Com a IA": nobody is assigned and an AI answers it: a CRM AI
#               agent of the inbox, or another bot (Chatwoot keeps bot
#               conversations pending).
#   mine      - "Minhas": only the person has it (Crm::AttendancePeople), also a
#               closed one with an alert they took and did not finish.
#   shared    - "Compartilhadas": the person has it together with somebody else:
#               "Também atendem", or a case taken by one in the conversation of
#               the other.
#   team      - "Com a equipe": with other people of the team only, whoever they
#               are. Narrowed by person, team and inbox (filters).
#   pending   - "Pendências": the resolved and snoozed conversations the AI read
#               (Crm::Ai::PendingAnalysis) and found still waiting for the team:
#               a reply (needs_reply) or a promise (team_promise). type narrows
#               it to one of the two. Needs the AI module. Out once a person
#               marks it as done.
# Administrators see every inbox; agents see the inboxes they belong to, less
# what their role does not open. The
# alerts follow Crm::AiAlertScope and only count with their module on.
#
# The conversation of a phone call ("Ligação (Twilio)" inbox) is not work of
# this page by itself: what is left to do is the call to return, in Ligações.
# It shows here only while it has an AI alert (a handoff or a case).
#
# Emails are never here, not even with an AI alert: they live in the Webmail.
#
# Every tab and count can be narrowed by a search (query, Crm::AttendanceSearch)
# and to the customers waiting for hours (late), wherever they are; Pendências
# has nobody being answered, so late does not change it.
class Crm::Attendance
  include Crm::AttendanceWaiting
  include Crm::AttendancePeople

  TABS = %w[queue guidance automatic mine shared team pending].freeze
  TEAM_FILTERS = %i[assignee_id team_id inbox_id].freeze
  GUIDANCE_TYPES = %w[handoff case].freeze
  LATE_HOURS = [4, 24, 48].freeze
  ACTIVE_STATUSES = %w[open pending].freeze

  def initialize(account:, user:, administrator:)
    @account = account
    @user = user
    @administrator = administrator
  end

  # WhatsApp groups stay out of the Atendimento: the AI never answers them
  # and they have a list of their own ("Grupos"). So do emails (the Webmail).
  def visible
    scope = Conversations::ChannelRule.without_email(@account.conversations.where(group_chat: false), @account)
    return scope if @administrator

    inboxes = @user.inboxes.where(account_id: @account.id).select(:id)
    Conversations::RoleScope.for(@account, @user).apply(scope.where(inbox_id: inboxes))
  end

  def counts(query: nil, late: nil)
    TABS.index_with { |tab| conversations(tab, query: query, late: late).count }
  end

  # How many of the AI's requests are of each kind, for the type filter.
  def guidance_type_counts(query: nil, late: nil)
    GUIDANCE_TYPES.index_with { |type| conversations('guidance', type: type, query: query, late: late).count }
  end

  def conversations(tab, type: nil, filters: {}, query: nil, late: nil)
    scope = if tab == 'pending'
              CrmAiConversationAnalysis.pending_conversations(@account, visible, type)
            else
              late_only(of_tab(tab, type, filters), late)
            end
    searched(scope, query)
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

  def active
    Conversations::ChannelRule.without_phone(visible.where(status: ACTIVE_STATUSES), @account)
  end

  def of_tab(tab, type, filters)
    case tab
    when 'guidance' then visible.where(id: asking_ids(type))
    when 'automatic' then automatic(active.where(assignee_id: nil)).where.not(id: open_alert_conversation_ids)
    when 'mine' then without_others(with_me)
    when 'shared' then with_others(with_me)
    when 'team' then with_team(filters)
    else queue(waiting_scope).where.not(id: open_alert_conversation_ids + taken_people.keys)
    end
  end

  # The customer has been waiting for an answer for more than these hours.
  def late_only(scope, hours)
    hours ? scope.where(status: ACTIVE_STATUSES, waiting_since: ..hours.hours.ago) : scope
  end

  def searched(scope, query)
    Crm::AttendanceSearch.new(@account, query).apply(scope)
  end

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

  def asking_ids(type)
    case type
    when 'handoff' then open_handoff_conversation_ids
    when 'case' then open_case_conversation_ids
    else open_alert_conversation_ids
    end
  end

  def ai_blocked?
    return @ai_blocked if defined?(@ai_blocked)

    # The provider is checked per inbox, by its entry agent.
    @ai_blocked = Crm::Ai::Client.account_blocked_reason(@account, provider_ready: true).present?
  end

  def ready_entry_agent?(inbox_id)
    readiness.ready?(entry_agents[inbox_id])
  end

  # inbox id => the agent that answers first there.
  def entry_agents
    @entry_agents ||= begin
      ids = CrmAiAgentInbox.joins(:crm_ai_agent).where(crm_ai_agents: { account_id: @account.id, enabled: true }).pluck(:inbox_id) |
            CrmAiRouterInbox.joins(:crm_ai_router).where(crm_ai_routers: { account_id: @account.id, enabled: true }).pluck(:inbox_id)
      CrmAiAgent.entry_agents(@account.inboxes.where(id: ids).to_a)
    end
  end

  def readiness
    @readiness ||= Crm::Ai::Readiness.new(@account)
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
end
