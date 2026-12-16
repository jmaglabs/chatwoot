# Realtime updates for the funnel boards (crm.task_created / crm.task_updated /
# crm.task_deleted). Boards are only visible to account admins and funnel
# members, so only their pubsub tokens receive the events.
class CrmFunnelCableListener < BaseListener
  include Events::Types

  def crm_task_created(event)
    task = event.data[:task]
    broadcast(task.funnel, CRM_TASK_CREATED, task.push_event_data)
  end

  def crm_task_updated(event)
    task = event.data[:task]
    broadcast(task.funnel, CRM_TASK_UPDATED, task.push_event_data)
  end

  def crm_task_deleted(event)
    funnel = CrmFunnel.find_by(id: event.data[:funnel_id])
    broadcast(funnel, CRM_TASK_DELETED, event.data[:task_data]) if funnel.present?
  end

  private

  def broadcast(funnel, event_name, task_data)
    tokens = funnel.realtime_tokens
    return if tokens.blank?

    payload = { funnel_id: funnel.id, task: task_data, account_id: funnel.account_id }
    # Lets the board recognise (and skip) changes made by the same user.
    payload[:performer] = Current.user.push_event_data if Current.user.present?
    ActionCableBroadcastJob.perform_later(tokens, event_name, payload)
  end
end
