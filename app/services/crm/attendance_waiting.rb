# What of Crm::Attendance waits for a person and what the AI or a bot answers.
# With "Conversa nova nasce pendente" (Conversations::PendingRule) a pending
# conversation waits to be taken, also when the system already chose someone for
# it, unless the AI or a bot really answers that contact there.
module Crm::AttendanceWaiting
  private

  def pending_rule?
    @pending_rule ||= Conversations::PendingRule.enabled?(@account)
  end

  # What the queue looks at.
  def waiting_scope
    unassigned = active.where(assignee_id: nil)
    pending_rule? ? unassigned.or(active.where(status: :pending)) : unassigned
  end

  # Assigned to a person who has it.
  def taken_scope
    in_hands(active.where.not(assignee_id: nil))
  end

  def mine_scope
    in_hands(active.answered_by(@user))
  end

  # With the rule, nobody has a pending conversation yet: it opens when a person takes it.
  def in_hands(scope)
    pending_rule? ? scope.where.not(status: :pending) : scope
  end

  # A pending conversation is with a bot (or a chatbot, which still answers a contact with the AI blocked).
  def automatic(unassigned)
    return automatic_by_pending_rule(unassigned) if pending_rule?

    running = unassigned.where.not(id: paused_ids).where.not(id: missed_by_ai_ids)
    running.where(inbox_id: ai_inbox_ids).where.not(contact_id: ai_blocked_contact_ids)
           .or(running.where(status: :pending).where.not(inbox_id: blocked_ai_inbox_ids))
  end

  def automatic_by_pending_rule(unassigned)
    running = unassigned.where(assignee_id: nil).where.not(id: paused_ids).where.not(id: missed_by_ai_ids)
                        .where.not(contact_id: blacklisted_contact_ids)
    running.where(inbox_id: ai_inbox_ids).where.not(contact_id: ai_blocked_contact_ids)
           .or(running.where(status: :pending, inbox_id: bot_inbox_ids - blocked_ai_inbox_ids))
  end

  def queue(unassigned)
    return queue_by_pending_rule(unassigned) if pending_rule?

    waiting = unassigned.where(status: :open).where.not(inbox_id: ai_inbox_ids)
    waiting = waiting.or(unassigned.where(status: :open, contact_id: ai_blocked_contact_ids))
    unassigned.where(id: paused_ids).or(unassigned.where(id: missed_by_ai_ids)).or(waiting).or(unassigned.where(inbox_id: blocked_ai_inbox_ids))
  end

  def queue_by_pending_rule(waiting)
    waiting.where.not(id: automatic_by_pending_rule(waiting).select(:id))
  end

  # Where a chatbot also answers, the AI has only its part.
  def missed_by_ai_ids
    Crm::AiAgents::MissedMessages.in(active.where(assignee_id: nil, inbox_id: ai_inbox_ids - bot_inbox_ids)).select(:id)
  end

  # Inboxes with a chatbot or an external bot.
  def bot_inbox_ids
    @bot_inbox_ids ||= @account.inboxes.select(&:non_ai_bot_active?).map(&:id)
  end

  def blacklisted_contact_ids
    ContactBlacklistEntry.where(account_id: @account.id).where.not(contact_id: nil).select(:contact_id)
  end
end
