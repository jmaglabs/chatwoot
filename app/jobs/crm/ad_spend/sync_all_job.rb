# Every 3 hours (config/schedule.yml): reads the spend of each ad account an
# administrator chose. Does nothing for accounts without one or with the Ads
# module off.
class Crm::AdSpend::SyncAllJob < ApplicationJob
  queue_as :low

  SPREAD = 10.seconds

  def self.enqueue_for(account_id, platform:)
    CrmAdAccount.enabled.on_platform(platform).where(account_id: account_id).pluck(:id).each { |id| Crm::AdSpend::SyncJob.perform_later(id) }
  end

  def perform
    ids = CrmAdAccount.enabled.where(account_id: Account.feature_crm_ads.select(:id)).order(:id).pluck(:id)
    ids.each_with_index { |id, index| Crm::AdSpend::SyncJob.set(wait: index * SPREAD).perform_later(id) }
  end
end
