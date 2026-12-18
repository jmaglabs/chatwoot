# Reads the spend of one ad account (Crm::AdSpend::Sync), one reading at a time
# per ad account. Out of time: goes on right away. Limit of the platform: goes
# on when it allows. No answer: the next 3-hour run tries again.
class Crm::AdSpend::SyncJob < MutexApplicationJob
  queue_as :low
  discard_on LockAcquisitionError

  LOCK_TIMEOUT = 20.minutes

  def perform(ad_account_id)
    ad_account = CrmAdAccount.find_by(id: ad_account_id)
    return if ad_account.nil?

    outcome = nil
    with_lock("CRM_AD_SPEND_SYNC::#{ad_account_id}", LOCK_TIMEOUT) { outcome = Crm::AdSpend::Sync.new(ad_account).perform }
    self.class.perform_later(ad_account_id) if outcome == :more
    self.class.set(wait_until: ad_account.retry_at + 5.seconds).perform_later(ad_account_id) if outcome == :waiting
  end
end
