# Every 5 minutes: starts the flows with the "silence" trigger on the open
# conversations where the customer has not answered for the configured hours.
# At most MAX_STARTS runs per scan (and PER_FLOW_MAX per flow, so one flow
# cannot take the whole batch); the rest waits for the next scan.
class Crm::Followups::SilenceScanJob < ApplicationJob
  queue_as :scheduled_jobs

  MAX_STARTS = 200
  PER_FLOW_MAX = 50

  def perform
    remaining = MAX_STARTS
    flows = CrmFollowupFlow.active.triggered_by('silence').where(account_id: Account.feature_crm_followups.select(:id))
    flows.find_each do |flow|
      break if remaining <= 0

      ids = Crm::Followups::SilenceFinder.new(flow).conversation_ids(limit: [remaining, PER_FLOW_MAX].min)
      Conversation.where(id: ids, account_id: flow.account_id).find_each do |conversation|
        remaining -= 1 if Crm::Followups::Starter.start(flow: flow, conversation: conversation, reason: 'silence')
      end
    end
  end
end
