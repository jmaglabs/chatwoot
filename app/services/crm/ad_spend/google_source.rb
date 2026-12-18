# Reads ad accounts and spend from Google Ads (Crm::AdSpend::GoogleClient), in
# the same shape as Crm::AdSpend::MetaSource. An ad group of Google is what
# Meta calls an ad set. Some campaigns have no ad of their own in the report
# (Performance Max and the like): their cost comes by campaign, as one line
# whose id is "campaign-<campaign id>".
class Crm::AdSpend::GoogleSource
  MAX_PAGES = 200
  READ_TIMEOUT = 60
  # Logins with more ad accounts than this see the first ones.
  MAX_LOGINS = 50
  # The person waits for this list: ask for a few ad accounts at the same time.
  LOGINS_AT_ONCE = 5
  MICROS = 1_000_000.to_d
  # Campaigns that always report by ad. The others do it by campaign.
  AD_LEVEL_TYPES = %w[SEARCH DISPLAY SHOPPING VIDEO MULTI_CHANNEL DEMAND_GEN HOTEL].freeze

  ACCOUNT_QUERY = 'SELECT customer.id, customer.descriptive_name, customer.currency_code, customer.time_zone, customer.manager FROM customer'.freeze
  CLIENTS_QUERY = <<~GAQL.squish.freeze
    SELECT customer_client.id, customer_client.descriptive_name, customer_client.currency_code, customer_client.time_zone
    FROM customer_client WHERE customer_client.manager = FALSE AND customer_client.status = 'ENABLED'
  GAQL
  METRICS = 'segments.date, metrics.cost_micros, metrics.impressions, metrics.clicks, customer.currency_code'.freeze
  ADS_QUERY = <<~GAQL.squish.freeze
    SELECT campaign.id, campaign.name, ad_group.id, ad_group.name, ad_group_ad.ad.id, ad_group_ad.ad.name,
    ad_group_ad.ad.responsive_search_ad.headlines, #{METRICS} FROM ad_group_ad
  GAQL
  CAMPAIGNS_QUERY = "SELECT campaign.id, campaign.name, campaign.advertising_channel_type, #{METRICS} FROM campaign".freeze

  # Id that stands for a whole campaign in the report.
  def self.campaign_ad_id(campaign_id)
    "campaign-#{campaign_id}"
  end

  def initialize(connection, login_id: nil, read_timeout: READ_TIMEOUT)
    @client = Crm::AdSpend::GoogleClient.new(connection, read_timeout: read_timeout)
    @login_id = login_id.presence
  end

  # Ad accounts the login reads, directly or through a manager account:
  # [{ external_id:, name:, currency:, time_zone:, active:, login_external_id: }]
  def ad_accounts
    found = @client.accessible_ids.first(MAX_LOGINS).each_slice(LOGINS_AT_ONCE).flat_map do |ids|
      ids.map { |id| in_background { accounts_of(id) } }.flat_map(&:value)
    end
    direct, managed = found.compact.partition { |row| row[:login_external_id].nil? }
    (direct + managed).uniq { |row| row[:external_id] }.sort_by { |row| row[:name].to_s.downcase }
  end

  # Yields the rows of each page: spend per ad per day from `first` to `last`.
  def each_spend_page(external_id, first, last)
    period = " WHERE segments.date BETWEEN '#{first.iso8601}' AND '#{last.iso8601}'"
    by_ad = Set.new
    each_page(external_id, ADS_QUERY + period, @login_id) do |results|
      by_ad.merge(results.map { |result| result.dig('campaign', 'id').to_s })
      yield results.filter_map { |result| ad_row(result) }
    end
    each_page(external_id, CAMPAIGNS_QUERY + period, @login_id) do |results|
      yield results.filter_map { |result| campaign_row(result) unless by_ad.include?(result.dig('campaign', 'id').to_s) }
    end
  end

  # Google does not say how close the limit is: it only refuses past it.
  def pause_if_close_to_limit!; end

  private

  def each_page(customer_id, query, login_id)
    token = nil
    MAX_PAGES.times do
      body = @client.search(customer_id, query, login_id: login_id, page_token: token)
      yield Array(body['results']).grep(Hash)
      token = body['nextPageToken'].presence
      return if token.nil?
    end
    raise Crm::AdSpend::Error.new(:too_much_data, 'too many pages')
  end

  # The error of a thread comes out where its value is read.
  def in_background(&)
    Thread.new(&).tap { |thread| thread.report_on_exception = false }
  end

  # The ad account itself, or the ones under it when it is a manager.
  def accounts_of(id)
    customer = own_details(id)
    return [] if customer.nil?

    customer['manager'] ? clients_of(id) : [ad_account(customer)]
  end

  # nil for an ad account that was closed or never finished: the others still show.
  def own_details(id)
    @client.search(id, ACCOUNT_QUERY, login_id: id)['results']&.first&.dig('customer')
  rescue Crm::AdSpend::Error => e
    raise unless e.reason == :access_lost
  end

  def clients_of(manager_id)
    found = []
    each_page(manager_id, CLIENTS_QUERY, manager_id) do |results|
      found.concat(results.map { |result| ad_account(result['customerClient'], login_id: manager_id) })
    end
    found
  end

  def ad_account(customer, login_id: nil)
    id = customer.to_h['id'].to_s
    currency = currency(customer.to_h['currencyCode'])
    return if currency.nil? || !id.match?(/\A\d{1,64}\z/)

    { external_id: id, name: text(customer['descriptiveName']) || id, currency: currency, time_zone: customer['timeZone'].to_s.first(64).presence,
      active: true, login_external_id: login_id }
  end

  def ad_row(result)
    ad = result.dig('adGroupAd', 'ad')
    return if ad.blank? || ad['id'].blank?

    numbers(result)&.merge(
      external_ad_id: ad['id'].to_s, ad_name: text(ad['name']) || text(ad.dig('responsiveSearchAd', 'headlines', 0, 'text')),
      external_adset_id: result.dig('adGroup', 'id')&.to_s, adset_name: text(result.dig('adGroup', 'name'))
    )
  end

  def campaign_row(result)
    campaign = result['campaign'].to_h
    return if campaign['id'].blank? || AD_LEVEL_TYPES.include?(campaign['advertisingChannelType'])

    numbers(result)&.merge(external_ad_id: self.class.campaign_ad_id(campaign['id']), ad_name: text(campaign['name']),
                           external_adset_id: nil, adset_name: nil)
  end

  # 64-bit numbers come as text in this API.
  def numbers(result)
    metrics = result['metrics'].to_h
    { date: Date.iso8601(result.dig('segments', 'date').to_s), external_campaign_id: result.dig('campaign', 'id')&.to_s,
      campaign_name: text(result.dig('campaign', 'name')), spend: metrics['costMicros'].to_i / MICROS, impressions: metrics['impressions'].to_i,
      clicks: metrics['clicks'].to_i, currency: currency(result.dig('customer', 'currencyCode')) }
  rescue Date::Error
    nil
  end

  def text(value)
    value.to_s.squish.truncate(255).presence
  end

  def currency(value)
    code = value.to_s.upcase
    code if code.match?(/\A[A-Z]{3}\z/)
  end
end
