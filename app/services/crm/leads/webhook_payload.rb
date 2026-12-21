# Account webhook payload for crm_lead_updated.
class Crm::Leads::WebhookPayload
  def initialize(lead_change)
    @change = lead_change
    @mark = CrmLeadMark.find_by(contact_id: lead_change.contact_id)
  end

  def perform
    {
      event: 'crm_lead_updated',
      account: @change.account.webhook_data,
      contact: @change.contact.webhook_data,
      lead: { active: @mark&.active || false, status: @mark&.status, temperature: @mark&.temperature },
      change: { field: @change.field, from: @change.from_value, to: @change.to_value, reason: @change.reason,
                reason_text: @change.reason_text, changed_at: @change.changed_at.iso8601 },
      changed_by: @change.user&.webhook_data,
      task: task_data
    }
  end

  private

  def task_data
    task = @change.task
    { id: task.id, title: task.title, funnel_id: task.funnel_id } if task
  end
end
