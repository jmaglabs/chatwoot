# Atendimento: who is handling each active (open or pending) conversation.
#   queue     - waiting for a person: nobody is assigned and no AI answers it
#               (the inbox has no CRM AI agent, the AI passed it on, or the
#               AI cannot answer right now, e.g. no monthly budget).
#   automatic - nobody is assigned and an AI answers it: a CRM AI agent of the
#               inbox, or another bot (Chatwoot keeps bot conversations pending).
#   mine      - assigned to the person.
# Administrators see every inbox; agents see the inboxes they belong to.
class Crm::Attendance
  TABS = %w[queue automatic mine].freeze
  ACTIVE_STATUSES = %w[open pending].freeze

  def initialize(account:, user:, administrator:)
    @account = account
    @user = user
    @administrator = administrator
  end

  def visible
    scope = @account.conversations
    return scope if @administrator

    scope.where(inbox_id: @user.inboxes.where(account_id: @account.id).select(:id))
  end

  def counts
    TABS.index_with { |tab| conversations(tab).count }
  end

  def conversations(tab)
    active = visible.where(status: ACTIVE_STATUSES)
    case tab
    when 'mine' then active.where(assignee_id: @user.id)
    when 'automatic' then automatic(active.where(assignee_id: nil))
    else queue(active.where(assignee_id: nil))
    end
  end

  # Inboxes where a CRM AI agent answers first (an inbox with an external
  # bot ignores its CRM agents, as CrmAiAgent.active_for does). While the AI
  # cannot answer (turned off, no budget, no provider), none: people must.
  def ai_inbox_ids
    ai_blocked? ? [] : linked_ai_inbox_ids
  end

  private

  def ai_blocked?
    return @ai_blocked if defined?(@ai_blocked)

    @ai_blocked = Crm::Ai::Client.new(account: @account, feature: 'agent').blocked_reason.present?
  end

  def linked_ai_inbox_ids
    @linked_ai_inbox_ids ||= begin
      linked = CrmAiAgentInbox.joins(:crm_ai_agent).where(crm_ai_agents: { account_id: @account.id, enabled: true }).select(:inbox_id)
      @account.inboxes.where(id: linked).reject(&:external_bot_active?).map(&:id)
    end
  end

  # CRM AI inboxes keep new conversations pending for the AI; while it is
  # blocked those wait for a person.
  def blocked_ai_inbox_ids
    ai_blocked? ? linked_ai_inbox_ids : []
  end

  def paused_ids
    CrmAiHandoff.paused.where(account_id: @account.id).select(:conversation_id)
  end

  def automatic(unassigned)
    running = unassigned.where.not(id: paused_ids)
    running.where(inbox_id: ai_inbox_ids).or(running.where(status: :pending).where.not(inbox_id: blocked_ai_inbox_ids))
  end

  def queue(unassigned)
    waiting = unassigned.where(status: :open).where.not(inbox_id: ai_inbox_ids)
    unassigned.where(id: paused_ids).or(waiting).or(unassigned.where(inbox_id: blocked_ai_inbox_ids))
  end
end
