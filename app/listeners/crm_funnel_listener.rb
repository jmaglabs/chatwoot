class CrmFunnelListener < BaseListener
  # WhatsApp groups never get funnel cards.
  def conversation_created(event)
    return if event.data[:conversation]&.group_chat?
    return unless funnels_on?(event.data[:conversation])

    automation.conversation_created(event.data[:conversation])
  end

  # The "win the card" automation runs first; the route then skips cards it
  # already closed.
  def conversation_resolved(event)
    conversation = event.data[:conversation]
    return unless funnels_on?(conversation)

    automation.conversation_resolved(conversation, performed_by: event.data[:performed_by])
    route_event(:conversation_resolved, conversation)
  end

  # Reopened = the status went from resolved back to open (or pending, when a
  # bot answers first). conversation.opened carries no previous status.
  def conversation_updated(event)
    from, to = status_change(event.data[:changed_attributes])
    return unless from.to_s == 'resolved' && %w[open pending].include?(to.to_s)

    route_event(:conversation_reopened, event.data[:conversation])
  end

  # Only public messages from the customer count as a reply. When the reply
  # reopened a resolved conversation, funnels with a `conversation_reopened`
  # route leave the move to that event (whichever job runs first); the other
  # funnels still follow `customer_replied`.
  def message_created(event)
    message = event.data[:message]
    return unless message&.incoming? && !message.private?
    return if message.conversation&.group_chat?

    skip = event.data[:reopened_conversation] ? Crm::Funnels::EventRouter::REOPEN_EVENT : nil
    route_event(:customer_replied, message.conversation, unless_routed: skip)
  end

  def support_case_created(event)
    route_event(:case_opened, event.data[:conversation] || event.data[:support_case]&.conversation)
  end

  def crm_task_created(event)
    task = event.data[:task]
    return unless funnels_on?(task)

    automation.task_assigned(task) if task.assignee_id.present?
    automation.task_closed(task, performed_by: event.data[:performed_by]) if task.closed_at.present?
  end

  def crm_task_updated(event)
    task = event.data[:task]
    return unless Array(event.data[:changed_attributes]).include?('assignee_id') && task.assignee_id.present?
    return unless funnels_on?(task)

    automation.task_assigned(task)
  end

  def crm_task_stage_changed(event)
    return unless funnels_on?(event.data[:task])

    automation.task_closed(event.data[:task], performed_by: event.data[:performed_by])
  end

  private

  def route_event(name, conversation, unless_routed: nil)
    return if conversation.blank? || !funnels_on?(conversation)

    Crm::Funnels::EventRouter.call(event: name, conversation: conversation, unless_routed: unless_routed)
  end

  # Funnels module off for the account: no card is created, moved or closed.
  def funnels_on?(record)
    record.present? && AccountModules.enabled?(record.account, 'crm_funnels')
  end

  def status_change(changed_attributes)
    return [] unless changed_attributes.is_a?(Hash)

    Array(changed_attributes['status'] || changed_attributes[:status])
  end

  def automation
    Crm::Funnels::AutomationService.new
  end
end
