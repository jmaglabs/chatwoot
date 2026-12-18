# Saves which ad accounts of a platform the report uses. Only ad accounts the
# token can read right now are accepted (name, currency and time zone come from
# the platform, not from the browser). The ones left out stop being read; their numbers stay.
class Crm::AdSpend::AccountSelection
  # Someone is waiting on the screen.
  READ_TIMEOUT = 10

  def initialize(connection)
    @connection = connection
    @account_id = connection.account_id
  end

  # What the platform lists for the token now.
  def available
    @available ||= @connection.ads_source(read_timeout: READ_TIMEOUT).ad_accounts
  end

  # Asks only about new ones, so turning off works without the platform. Returns
  # the ids it does not show to this token; nothing is saved when there is any.
  def save(external_ids)
    ids = Array(external_ids).map(&:to_s).uniq
    added = ids - saved.enabled.pluck(:external_id)
    unknown = added.any? ? added - available.pluck(:external_id) : []
    return unknown if unknown.any?

    CrmAdAccount.transaction do
      saved.enabled.where.not(external_id: ids).find_each { |ad_account| ad_account.update!(enabled: false) }
      added.each { |id| choose(id) }
    end
    Crm::AdSpend::SyncAllJob.enqueue_for(@account_id, platform: @connection.ads_platform)
    []
  end

  private

  def saved
    CrmAdAccount.on_platform(@connection.ads_platform).where(account_id: @account_id)
  end

  def choose(external_id)
    ad_account = saved.find_or_initialize_by(external_id: external_id)
    details = available.find { |item| item[:external_id] == external_id }
    ad_account.update!(enabled: true, sync_status: 'pending', sync_error: nil, **details.slice(:name, :currency, :time_zone, :login_external_id))
  end
end
