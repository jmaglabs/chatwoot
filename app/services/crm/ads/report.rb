# Spend and return of the ads of an account (CRM > Anúncios, administrators
# only): what each ad cost (CrmAdSpend, read from the platform) next to what it
# brought here (conversations, leads and sales, see Crm::Ads::SalesByAd).
#
# A report covers one currency, the one of the ad accounts, with no conversion:
# a sale in another currency counts as a sale and stays out of value and return.
# Ads that brought conversations and are not in any chosen ad account (posts, or
# accounts nobody chose) go to `unlinked`, outside the totals, so the cost per
# conversation is never diluted by them.
class Crm::Ads::Report
  DEFAULT_CURRENCY = 'BRL'.freeze
  AD_COLUMNS = %i[external_ad_id ad_name external_adset_id adset_name external_campaign_id campaign_name ad_account_id].freeze

  def self.money_summaries(account, days:)
    currencies = CrmAdAccount.where(account_id: account.id).distinct.pluck(:currency).map { |code| code || DEFAULT_CURRENCY }.uniq.sort
    period = Crm::Ads::ReportPeriod.new(account, days: days)
    currencies.map { |currency| new(account: account, period: period, currency: currency).money_summary }
  end

  def initialize(account:, period: Crm::Ads::ReportPeriod.new(account), ad_account_id: nil, currency: nil)
    @account = account
    @period = period
    @ad_account = ad_accounts.find { |item| item.id == ad_account_id.to_i }
    @asked_currency = currency.to_s.upcase
  end

  def perform
    {
      from: @period.from.iso8601, to: @period.to.iso8601, time_zone: @period.zone.tzinfo.name,
      currency: currency, currencies: currencies,
      ad_account_id: @ad_account&.id, ad_accounts: ad_accounts.map { |item| ad_account_data(item) },
      totals: metrics.of(linked),
      campaigns: campaigns,
      unlinked: unlinked_data,
      daily: daily
    }
  end

  def money_summary
    metrics.of(linked).slice(:spend, :revenue, :return, :sales).merge(currency: currency)
  end

  # One flat row per ad, for the CSV file.
  def ad_rows
    sorted(linked + unlinked).map { |row| row_names(row).merge(metrics.of([row])) }
  end

  def currency
    @currency ||= if @ad_account
                    currency_of(@ad_account)
                  else
                    ([@asked_currency, DEFAULT_CURRENCY] & currencies).first || currencies.first || DEFAULT_CURRENCY
                  end
  end

  private

  def ad_accounts
    @ad_accounts ||= CrmAdAccount.where(account_id: @account.id).order(:name, :id).to_a
  end

  def currencies
    @currencies ||= ad_accounts.map { |item| currency_of(item) }.uniq.sort
  end

  # The platform may not have said the currency yet.
  def currency_of(ad_account)
    ad_account.currency || DEFAULT_CURRENCY
  end

  def selected_accounts
    @selected_accounts ||= @ad_account ? [@ad_account] : ad_accounts.select { |item| currency_of(item) == currency }
  end

  def ad_account_data(item)
    {
      id: item.id, platform: item.platform, name: item.name, external_id: item.external_id, currency: currency_of(item),
      time_zone: item.time_zone, time_zone_differs: item.zone.now.utc_offset != @period.zone.now.utc_offset,
      enabled: item.enabled, sync_status: item.sync_status, last_synced_at: item.last_synced_at&.iso8601, retry_at: item.retry_at&.iso8601,
      history_loaded: item.history_loaded?, history_from: item.history_loaded_from&.iso8601
    }
  end

  # Every ad with spend, a conversation or a sale in the period, by its id on
  # the platform.
  def rows
    @rows ||= begin
      external_ids = crm_ads.keys | spend.keys
      names = catalog(external_ids)
      external_ids.map { |external_id| build_row(external_id, crm_ads[external_id], names[external_id]) }
    end
  end

  def crm_ads
    @crm_ads ||= begin
      known = CrmAd.where(account_id: @account.id)
      known.where(id: conversations.keys | sales.keys).or(known.where(source_id: spend.keys)).index_by(&:source_id)
    end
  end

  def build_row(external_id, crm_ad, place)
    cost = spend.fetch(external_id, [0, 0, 0])
    {
      external_id: external_id, crm_ad: crm_ad, place: place,
      spend: cost[0], impressions: cost[1], clicks: cost[2],
      conversations: conversations.fetch(crm_ad&.id, 0), leads: leads.fetch(crm_ad&.id, []), sales: sales.fetch(crm_ad&.id, [])
    }
  end

  def linked
    @linked ||= begin
      ids = selected_accounts.map(&:id)
      rows.select { |row| row[:place] && ids.include?(row[:place][:ad_account_id]) }
    end
  end

  def unlinked
    @unlinked ||= @ad_account ? [] : rows.reject { |row| row[:place] }
  end

  def spend_scope
    CrmAdSpend.where(account_id: @account.id, ad_account_id: selected_accounts.map(&:id), date: @period.dates)
  end

  def spend
    @spend ||= spend_scope.group(:external_ad_id)
                          .pluck(:external_ad_id, Arel.sql('SUM(spend)'), Arel.sql('SUM(impressions)::bigint'), Arel.sql('SUM(clicks)::bigint'))
                          .to_h { |id, *values| [id, values] }
  end

  # Where each ad lives (campaign and ad set) and its names, from its latest
  # day with spend, whatever the period.
  def catalog(external_ids)
    CrmAdSpend.where(account_id: @account.id, external_ad_id: external_ids)
              .select('DISTINCT ON (external_ad_id) *').order(:external_ad_id, date: :desc, id: :desc)
              .to_h { |row| [row.external_ad_id, row.slice(*AD_COLUMNS).symbolize_keys] }
  end

  def clicks
    CrmAdClick.where(account_id: @account.id, clicked_at: @period.times)
  end

  def conversations
    @conversations ||= clicks.group(:ad_id).count
  end

  # { ad_id => ids of the people marked as leads who clicked it }
  def leads
    @leads ||= clicks.joins('JOIN crm_lead_marks ON crm_lead_marks.contact_id = crm_ad_clicks.contact_id AND crm_lead_marks.active')
                     .distinct.pluck(:ad_id, :contact_id)
                     .group_by(&:first).transform_values { |pairs| pairs.map(&:last) }
  end

  def sales
    @sales ||= Crm::Ads::SalesByAd.new(@account, @period).perform.group_by(&:ad_id)
  end

  def campaigns
    grouped(linked, :external_campaign_id, :campaign_name) do |campaign_rows|
      { adsets: grouped(campaign_rows, :external_adset_id, :adset_name) { |adset_rows| { ads: sorted(adset_rows).map { |row| ad_data(row) } } } }
    end
  end

  def grouped(list, id_key, name_key)
    groups = list.group_by { |row| row[:place].values_at(:ad_account_id, id_key) }
    groups = groups.map do |(_, id), group|
      { id: id, name: group.first[:place][name_key], **metrics.of(group), **yield(group) }
    end
    groups.sort_by { |group| [-group[:spend], -group[:conversations], group[:name].to_s] }
  end

  def sorted(list)
    list.sort_by { |row| [-row[:spend], -row[:conversations], row[:external_id]] }
  end

  def ad_data(row)
    crm_ad = row[:crm_ad]
    {
      id: row[:external_id], name: row.dig(:place, :ad_name) || crm_ad&.headline,
      crm_ad_id: crm_ad&.id, **metrics.of([row])
    }
  end

  def unlinked_data
    return if unlinked.empty?

    { ads: sorted(unlinked).map { |row| ad_data(row) }, **metrics.of(unlinked).slice(:conversations, :leads, :sales, :sales_without_value, :revenue) }
  end

  def row_names(row)
    place = row[:place] || {}
    {
      campaign: place[:campaign_name], adset: place[:adset_name], ad: place[:ad_name] || row[:crm_ad]&.headline,
      ad_id: row[:external_id], currency: currency
    }
  end

  def metrics
    @metrics ||= Crm::Ads::ReportMetrics.new(currency)
  end

  def daily
    costs = spend_scope.group(:date).sum(:spend)
    by_day = linked.flat_map { |row| row[:sales] }.group_by(&:date)
    @period.dates.map do |date|
      day_sales = by_day.fetch(date, [])
      { date: date.iso8601, spend: metrics.money(costs.fetch(date, 0)), sales: day_sales.size, revenue: metrics.value_of(day_sales)[:revenue] }
    end
  end
end
