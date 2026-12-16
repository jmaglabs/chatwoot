# Every 5 minutes: starts the flows with the "silence" trigger on the open
# conversations where the customer has not answered for the configured hours.
# At most MAX_STARTS runs per scan; the rest waits for the next scan.
class Crm::Followups::SilenceScanJob < ApplicationJob
  queue_as :scheduled_jobs

  MAX_STARTS = 200

  def perform
    remaining = MAX_STARTS
    CrmFollowupFlow.active.triggered_by('silence').find_each do |flow|
      break if remaining <= 0

      ids = Crm::Followups::SilenceFinder.new(flow).conversation_ids(limit: remaining)
      Conversation.where(id: ids, account_id: flow.account_id).find_each do |conversation|
        remaining -= 1 if Crm::Followups::Starter.start(flow: flow, conversation: conversation, reason: 'silence')
      end
    end
  end
end
