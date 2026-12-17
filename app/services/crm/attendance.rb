# Atendimento: who is handling each active (open or pending) conversation.
#   queue     - waiting for a person: nobody is assigned and no AI answers it
#               (the inbox has no CRM AI agent, or the AI passed it on).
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
  # bot ignores its CRM agents, as CrmAiAgent.active_for does).
  def ai_inbox_ids
    @ai_inbox_ids ||= begin
      linked = CrmAiAgentInbox.joins(:crm_ai_agent).where(crm_ai_agents: { account_id: @account.id }).select(:inbox_id)
      @account.inboxes.where(id: linked).reject(&:external_bot_active?).map(&:id)
    end
  end

  private

  def paused_ids
    CrmAiHandoff.paused.where(account_id: @account.id).select(:conversation_id)
  end

  def automatic(unassigned)
    running = unassigned.where.not(id: paused_ids)
    running.where(inbox_id: ai_inbox_ids).or(running.where(status: :pending))
  end

  def queue(unassigned)
    unassigned.where(id: paused_ids).or(unassigned.where(status: :open).where.not(inbox_id: ai_inbox_ids))
  end
end
