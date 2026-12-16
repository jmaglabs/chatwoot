# Finds the active flows a CRM event should start and starts them. Called by
# CrmFollowupListener; every lookup stays inside the account of the event.
# `occurred_at` is when the event happened: a flow only starts for events that
# happened after it was turned on (events queued before do not count).
class Crm::Followups::Triggers
  class << self
    # A card entered a stage (created there or moved there).
    def stage_entered(task, performed_by: nil, occurred_at: Time.current)
      return if task.nil? || task.conversation_id.blank?

      flows = flows_for(task.account_id, 'stage_entered', occurred_at).select do |flow|
        flow.config_id('stage_id') == task.stage_id && flow.config_id('funnel_id') == task.funnel_id
      end
      # A flow that moved the card itself does not start again because of it.
      start_all(without_flow(flows, performed_by), task.conversation, 'stage_entered')
    end

    # A support case was opened (a flow that opened it does not start again).
    def case_opened(support_case, performed_by: nil, occurred_at: Time.current)
      conversation = support_case&.conversation
      return if conversation.nil?

      flows = flows_for(conversation.account_id, 'case_opened', occurred_at)
      start_all(without_flow(flows, performed_by), conversation, 'case_opened')
    end

    def lead_received(conversation:, lead_source: nil, occurred_at: Time.current)
      return if conversation.nil?

      flows = flows_for(conversation.account_id, 'lead_received', occurred_at).select do |flow|
        wanted = flow.config_id('lead_source_id')
        wanted.nil? || wanted == lead_source&.id
      end
      start_all(flows, conversation, 'lead_received')
    end

    private

    def without_flow(flows, performed_by)
      return flows unless performed_by.is_a?(CrmFollowupFlow)

      flows.reject { |flow| flow.id == performed_by.id }
    end

    def flows_for(account_id, trigger_type, occurred_at)
      CrmFollowupFlow.active.triggered_by(trigger_type).where(account_id: account_id).order(:id)
                     .select { |flow| flow.enrolls_events_at?(occurred_at) }
    end

    def start_all(flows, conversation, reason)
      return if conversation.nil?

      flows.filter_map do |flow|
        Crm::Followups::Starter.start(flow: flow, conversation: conversation, reason: reason)
      end
    end
  end
end
