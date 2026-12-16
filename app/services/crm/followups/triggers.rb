# Finds the active flows a CRM event should start and starts them. Called by
# CrmFollowupListener; every lookup stays inside the account of the event.
class Crm::Followups::Triggers
  class << self
    # A card entered a stage (created there or moved there).
    def stage_entered(task, performed_by: nil)
      return if task.nil? || task.conversation_id.blank?

      flows = flows_for(task.account_id, 'stage_entered').select do |flow|
        flow.config_id('stage_id') == task.stage_id && flow.config_id('funnel_id') == task.funnel_id
      end
      # A flow that moved the card itself does not start again because of it.
      flows.reject! { |flow| performed_by.is_a?(CrmFollowupFlow) && performed_by.id == flow.id }
      start_all(flows, task.conversation, 'stage_entered')
    end

    def case_opened(support_case)
      conversation = support_case&.conversation
      return if conversation.nil?

      start_all(flows_for(conversation.account_id, 'case_opened'), conversation, 'case_opened')
    end

    def lead_received(conversation:, lead_source: nil)
      return if conversation.nil?

      flows = flows_for(conversation.account_id, 'lead_received').select do |flow|
        wanted = flow.config_id('lead_source_id')
        wanted.nil? || wanted == lead_source&.id
      end
      start_all(flows, conversation, 'lead_received')
    end

    private

    def flows_for(account_id, trigger_type)
      CrmFollowupFlow.active.triggered_by(trigger_type).where(account_id: account_id).order(:id).to_a
    end

    def start_all(flows, conversation, reason)
      return if conversation.nil?

      flows.filter_map do |flow|
        Crm::Followups::Starter.start(flow: flow, conversation: conversation, reason: reason)
      end
    end
  end
end
