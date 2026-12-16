# Follow-up flows: starts runs on CRM events, hands customer replies to the
# runs of the conversation and stops runs when the conversation is resolved.
class CrmFollowupListener < BaseListener
  def message_created(event)
    message = event.data[:message]
    return unless message.incoming? && !message.private?

    CrmFollowupRun.active.where(conversation_id: message.conversation_id, account_id: message.account_id).pluck(:id).each do |run_id|
      Crm::Followups::ReplyJob.perform_later(run_id, message.id)
    end
  end

  def conversation_resolved(event)
    conversation = event.data[:conversation]
    performed_by = event.data[:performed_by]
    CrmFollowupRun.active.where(conversation_id: conversation.id, account_id: conversation.account_id).find_each do |run|
      # The flow that resolved the conversation goes on to its next step.
      next if performed_by.is_a?(CrmFollowupFlow) && performed_by.id == run.flow_id

      Crm::Followups::Runner.new(run).cancel!('conversation_resolved')
    end
  end

  def crm_task_created(event)
    Crm::Followups::Triggers.stage_entered(event.data[:task], performed_by: event.data[:performed_by], occurred_at: occurred_at(event))
  end

  def crm_task_stage_changed(event)
    Crm::Followups::Triggers.stage_entered(event.data[:task], performed_by: event.data[:performed_by], occurred_at: occurred_at(event))
  end

  def support_case_created(event)
    Crm::Followups::Triggers.case_opened(event.data[:support_case], performed_by: event.data[:performed_by], occurred_at: occurred_at(event))
  end

  # Test leads sent from the lead source settings never start follow-ups.
  def crm_lead_received(event)
    return if event.data[:test]

    Crm::Followups::Triggers.lead_received(conversation: event.data[:conversation], lead_source: event.data[:lead_source],
                                           occurred_at: occurred_at(event))
  end

  private

  # When the event happened (events may be handled later by a queue).
  def occurred_at(event)
    time = event.timestamp
    time = Time.zone.parse(time) if time.is_a?(String)
    time || Time.current
  end
end
