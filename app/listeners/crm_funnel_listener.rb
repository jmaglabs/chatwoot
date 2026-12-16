class CrmFunnelListener < BaseListener
  def conversation_created(event)
    automation.conversation_created(event.data[:conversation])
  end

  def conversation_resolved(event)
    automation.conversation_resolved(event.data[:conversation], performed_by: event.data[:performed_by])
  end

  def crm_task_created(event)
    task = event.data[:task]
    automation.task_assigned(task) if task.assignee_id.present?
    automation.task_closed(task, performed_by: event.data[:performed_by]) if task.closed_at.present?
  end

  def crm_task_updated(event)
    task = event.data[:task]
    return unless Array(event.data[:changed_attributes]).include?('assignee_id') && task.assignee_id.present?

    automation.task_assigned(task)
  end

  def crm_task_stage_changed(event)
    automation.task_closed(event.data[:task], performed_by: event.data[:performed_by])
  end

  private

  def automation
    Crm::Funnels::AutomationService.new
  end
end
