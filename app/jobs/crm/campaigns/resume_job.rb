# Runs every 10 minutes (config/schedule.yml). Picks up running funnel
# campaigns whose Crm::Campaigns::ProcessJob chain was lost: they still have
# pending recipients and no recipient moved for STALE_AFTER. It only enqueues
# the processing job again; drafts, cancelled and finished campaigns are never
# touched. Never sends twice: each recipient is claimed with a conditional
# pending -> queued/enrolled update (Crm::Campaigns::Processor), and the unique
# (campaign, conversation) index keeps one recipient per conversation, so an
# extra job that overlaps a slow one only finds nothing left to claim.
class Crm::Campaigns::ResumeJob < ApplicationJob
  queue_as :scheduled_jobs

  STALE_AFTER = 15.minutes

  def perform
    stale_campaign_ids.each { |id| Crm::Campaigns::ProcessJob.perform_later(id) }
  end

  private

  def stale_campaign_ids
    CrmCampaign.running
               .where(CrmCampaignRecipient.pending.where('crm_campaign_recipients.campaign_id = crm_campaigns.id').arel.exists)
               .where.not(id: recently_moved_campaign_ids)
               .order(:id)
               .pluck(:id)
  end

  def recently_moved_campaign_ids
    CrmCampaignRecipient.joins(:campaign)
                        .merge(CrmCampaign.running)
                        .where(crm_campaign_recipients: { updated_at: STALE_AFTER.ago.. })
                        .select(:campaign_id)
  end
end
