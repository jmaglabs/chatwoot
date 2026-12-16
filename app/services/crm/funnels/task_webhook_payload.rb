# Account webhook payload for crm_task_created / crm_task_stage_changed.
class Crm::Funnels::TaskWebhookPayload
  def initialize(task:, event:, previous_stage: nil)
    @task = task
    @event = event
    @previous_stage = previous_stage
  end

  def perform
    {
      event: @event,
      account: @task.account.webhook_data,
      task: @task.webhook_data,
      funnel: @task.funnel.push_event_data,
      previous_stage: @previous_stage,
      current_stage: @task.stage.push_event_data,
      conversation: conversation_data,
      contact: @task.contact&.webhook_data
    }
  end

  private

  def conversation_data
    conversation = @task.conversation
    return if conversation.blank?

    { id: conversation.id, display_id: conversation.display_id, inbox_id: conversation.inbox_id, status: conversation.status }
  end
end
