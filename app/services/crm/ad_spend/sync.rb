# Reads the spend of one ad account and saves it per ad per day.
# - Always: today and the 7 days before (the platform still corrects them), or
#   more when the last complete reading is older than that.
# - First time: goes back 90 days, one week at a time, newest first. Each week
#   is marked when it is complete, so a stopped reading continues from there.
# A saved row is corrected, never removed: the platform leaves out old ads that
# were deleted, and their cost is still real.
# With the access lost, the numbers stay and the administrators get one e-mail.
# Returns :done, :skipped, :more (out of time, call again), :waiting, :stopped or :failed.
class Crm::AdSpend::Sync
  RECENT_DAYS = 7
  HISTORY_DAYS = 90
  WINDOW_DAYS = 8
  MAX_RUNTIME = 10.minutes
  SPEND_KEY = %i[ad_account_id external_ad_id date].freeze

  def initialize(ad_account)
    @ad_account = ad_account
    @connection = CrmMetaConnection.for(ad_account.account_id)
  end

  def perform
    return :skipped unless @ad_account.readable? && @connection.token_configured?
    return stopped(Crm::AdSpend::Error.new(:access_lost, @connection.token_error)) unless @connection.readable_for_ads?

    @deadline = MAX_RUNTIME.from_now
    read_recent
    read_history ? :done : :more
  rescue Crm::AdSpend::Error => e
    stopped(e)
  end

  private

  def source
    @source ||= Crm::AdSpend::MetaSource.new(@connection)
  end

  def today
    @today ||= @ad_account.zone.today
  end

  def read_recent
    first = [today, @ad_account.synced_through || today].min - RECENT_DAYS
    first = [first, today - (HISTORY_DAYS - 1)].max
    last = today
    while last >= first
      start = [first, last - (WINDOW_DAYS - 1)].max
      read(start, last)
      last = start - 1
    end
    finish_recent(first)
  end

  def finish_recent(first)
    @ad_account.assign_attributes(synced_through: today, last_synced_at: Time.current, sync_status: 'ok', sync_error: nil, retry_at: nil)
    @ad_account.history_start ||= today - (HISTORY_DAYS - 1)
    @ad_account.history_loaded_from ||= first
    @ad_account.save!
  end

  def read_history
    until @ad_account.history_loaded?
      source.pause_if_close_to_limit!
      return false if out_of_time?

      last = @ad_account.history_loaded_from - 1
      first = [@ad_account.history_start, last - (WINDOW_DAYS - 1)].max
      read(first, last)
      @ad_account.update!(history_loaded_from: first)
    end
    true
  end

  # Fewer days when the platform says the answer is too big.
  def read(first, last)
    source.each_spend_page(@ad_account.external_id, first, last) { |rows| save(rows) }
  rescue Crm::AdSpend::Error => e
    raise if e.reason != :too_much_data || first == last

    middle = first + ((last - first).to_i / 2)
    read(middle + 1, last)
    read(first, middle)
  end

  def save(rows)
    rows = rows.map { |row| complete(row) }.uniq { |row| row.values_at(*SPEND_KEY) }
    return if rows.empty?

    CrmAdSpend.upsert_all(rows, unique_by: :index_crm_ad_spends_on_ad_account_ad_and_date) # rubocop:disable Rails/SkipsModelValidations
  end

  def complete(row)
    row.merge(account_id: @ad_account.account_id, ad_account_id: @ad_account.id, platform: @ad_account.platform,
              currency: row[:currency] || @ad_account.currency || @connection.currency)
  end

  def out_of_time?
    Time.current > @deadline
  end

  def stopped(error)
    case error.reason
    when :limit
      @ad_account.record_sync('waiting', retry_at: error.retry_at)
      :waiting
    when :token_refused, :access_lost
      lose_access(error)
      :stopped
    else
      @ad_account.record_sync('error', error: error.message)
      :failed
    end
  end

  # One e-mail when the account loses the access, not one per reading or ad account.
  def lose_access(error)
    told = CrmAdAccount.enabled.exists?(account_id: @ad_account.account_id, sync_status: 'access_lost')
    @ad_account.record_sync('access_lost', error: error.message)
    @connection.record_token_check(status: 'invalid', error: error.message) if error.reason == :token_refused
    return if told

    AdministratorNotifications::MetaCapiMailer.with(account: @ad_account.account)
                                              .alert('ads_stopped', [@ad_account.name, error.message.presence].compact.join(': ')).deliver_later
  end
end
