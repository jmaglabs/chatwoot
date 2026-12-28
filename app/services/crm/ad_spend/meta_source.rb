# Reads ad accounts and spend from the Meta Marketing API with the token or the
# Instagram login of the account (CrmMetaConnection). Reads only: never creates,
# pauses or changes an ad. The token goes only in the header (MetaCapi::Client); the `next` links of
# Meta carry it in the URL, so paging uses the cursor and never those links.
class Crm::AdSpend::MetaSource
  PAGE_SIZE = 500
  MAX_PAGES = 200
  READ_TIMEOUT = 60
  # Share of the limit (percent) that makes the reading stop by itself.
  PAUSE_AT = 75
  STOP_AT = 95
  DEFAULT_WAIT = 30.minutes
  MAX_WAIT = 24.hours
  LIMIT_CODES = [4, 17, 32, 613, 80_000, 80_003, 80_004].freeze
  # Code 100 is any wrong request: what it means is in the subcode.
  SUBCODES = { 33 => :access_lost, 1_487_534 => :too_much_data }.freeze
  ACCOUNT_FIELDS = 'account_id,name,currency,timezone_name,account_status'.freeze
  INSIGHT_FIELDS = 'campaign_id,campaign_name,adset_id,adset_name,ad_id,ad_name,spend,impressions,clicks,account_currency,date_start'.freeze
  # Without this filter Meta leaves out the spend of ads archived or deleted since.
  AD_STATUSES = %w[ACTIVE PAUSED DELETED ARCHIVED PENDING_REVIEW DISAPPROVED PREAPPROVED PENDING_BILLING_INFO CAMPAIGN_PAUSED
                   ADSET_PAUSED IN_PROCESS WITH_ISSUES].freeze

  def initialize(connection, read_timeout: READ_TIMEOUT)
    @client = MetaCapi::Client.new(connection.ads_credential, read_timeout: read_timeout)
    @filter_statuses = true
  end

  # Ad accounts the token can read: [{ external_id:, name:, currency:, time_zone:, active: }]
  def ad_accounts
    found = []
    each_page('/me/adaccounts', fields: ACCOUNT_FIELDS, limit: 200) { |rows| found.concat(rows.filter_map { |row| ad_account(row) }) }
    found.uniq { |row| row[:external_id] }.sort_by { |row| row[:name].to_s.downcase }
  end

  # Yields the rows of each page: spend per ad per day from `first` to `last`.
  def each_spend_page(external_id, first, last, &)
    path = "/act_#{external_id}/insights"
    each_page(path, **insight_params(first, last)) { |rows| yield(rows.filter_map { |row| spend_row(row) }) }
  rescue Crm::AdSpend::Error => e
    raise unless e.reason == :filter_refused

    @filter_statuses = false
    each_spend_page(external_id, first, last, &)
  end

  # Stops between two periods when Meta says the limit is close.
  def pause_if_close_to_limit!
    raise_limit if @usage && @usage.percent >= PAUSE_AT
  end

  private

  def insight_params(first, last)
    params = { level: 'ad', time_increment: 1, fields: INSIGHT_FIELDS, limit: PAGE_SIZE,
               time_range: { since: first.iso8601, until: last.iso8601 }.to_json }
    return params unless @filter_statuses

    params.merge(filtering: [{ field: 'ad.effective_status', operator: 'IN', value: AD_STATUSES }].to_json)
  end

  def each_page(path, **params)
    after = nil
    MAX_PAGES.times do
      body = fetch(path, after ? params.merge(after: after) : params)
      yield Array(body['data']).grep(Hash)
      paging = body['paging'].is_a?(Hash) ? body['paging'] : {}
      after = paging.dig('cursors', 'after').presence
      return if after.nil? || paging['next'].blank?

      raise_limit if @usage.percent >= STOP_AT
    end
    raise Crm::AdSpend::Error.new(:too_much_data, 'too many pages')
  end

  def fetch(path, params)
    result = @client.get(path, params)
    @usage = Crm::AdSpend::MetaUsage.new(result.headers)
    raise_error(result, params) unless result.ok
    result.body
  end

  def raise_error(result, params)
    raise_limit if LIMIT_CODES.include?(result.error_code)

    raise Crm::AdSpend::Error.new(reason_for(result, params), result.error_message.presence || "HTTP #{result.status}")
  end

  def reason_for(result, params)
    return :token_refused if result.token_refused?
    return :access_lost if result.permission_missing?
    return :too_much_data if too_much?(result)
    return :unavailable unless result.error_code == 100

    SUBCODES[result.error_subcode] || (params.key?(:filtering) ? :filter_refused : :unavailable)
  end

  # Code 1 is how Meta also says "reduce the amount of data", and a big ad account
  # may take too long. If it was something else, a single day fails too.
  def too_much?(result)
    result.read_timeout? || result.error_code == 1
  end

  def raise_limit
    wait = @usage.wait.to_i
    wait = DEFAULT_WAIT.to_i unless wait.positive?
    raise Crm::AdSpend::Error.new(:limit, retry_at: Time.current + wait.clamp(60, MAX_WAIT.to_i))
  end

  def ad_account(row)
    id = row['account_id'].to_s
    return unless id.match?(/\A\d{1,64}\z/)

    { external_id: id, name: text(row['name']) || id, currency: currency(row['currency']), time_zone: row['timezone_name'].to_s.first(64).presence,
      active: row['account_status'].to_i == 1 }
  end

  def spend_row(row)
    date = Date.iso8601(row['date_start'].to_s)
    return if row['ad_id'].blank?

    { date: date, **names(row), spend: BigDecimal(row['spend'].presence || '0'), impressions: row['impressions'].to_i, clicks: row['clicks'].to_i,
      currency: currency(row['account_currency']) }
  rescue ArgumentError
    nil
  end

  def names(row)
    { external_ad_id: id(row['ad_id']), ad_name: text(row['ad_name']),
      external_adset_id: id(row['adset_id']), adset_name: text(row['adset_name']),
      external_campaign_id: id(row['campaign_id']), campaign_name: text(row['campaign_name']) }
  end

  def id(value)
    value.to_s.first(64).presence
  end

  def text(value)
    value.to_s.squish.truncate(255).presence
  end

  def currency(value)
    code = value.to_s.upcase
    code if code.match?(/\A[A-Z]{3}\z/)
  end
end
