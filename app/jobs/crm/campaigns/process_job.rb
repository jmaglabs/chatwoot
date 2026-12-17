# Goes through the recipients of a started funnel campaign, one batch per run,
# and enqueues itself again while some are left. Only Crm::Campaigns::Launcher
# (the administrator's Start) enqueues it the first time. Safe to run twice:
# each recipient is claimed once (Crm::Campaigns::Processor).
class Crm::Campaigns::ProcessJob < ApplicationJob
  queue_as :low

  def perform(campaign_id)
    campaign = CrmCampaign.find_by(id: campaign_id)
    return unless campaign&.running?

    self.class.perform_later(campaign_id) if Crm::Campaigns::Processor.new(campaign).process_batch
  end
end
