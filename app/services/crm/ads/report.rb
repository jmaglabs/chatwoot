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
  AD_COLUMNS = %i[external_ad_id ad_name external_adset_id adset_name external_campaign_id campaign_name ad_account_id platform].freeze

  def self.money_summaries(account, days:)
    period = Crm::Ads::ReportPeriod.new(account, days: days)
    Crm::Ads::ReportAccounts.new(account).currencies.map { |currency| new(account: account, period: period, currency: currency).money_summary }
  end

  # `chosen`: platform, ad_account_id and currency (Crm::Ads::ReportAccounts).
  def initialize(account:, period: Crm::Ads::ReportPeriod.new(account), **chosen)
    @account = account
    @period = period
    @accounts = Crm::Ads::ReportAccounts.new(account, **chosen)
  end

  def perform
    {
      from: @period.from.iso8601, to: @period.to.iso8601, time_zone: @period.zone.tzinfo.name,
      currency: currency, currencies: @accounts.currencies, platform: @accounts.platform, platforms: @accounts.platforms,
      ad_account_id: @accounts.chosen&.id, ad_accounts: @accounts.data(@period.zone),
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

  private

  delegate :currency, to: :@accounts, private: true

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
    @linked ||= rows.select { |row| row[:place] && @accounts.ids.include?(row[:place][:ad_account_id]) }
  end

  def unlinked
    @unlinked ||= @accounts.chosen ? [] : rows.select { |row| row[:place].nil? && of_platform?(row[:crm_ad]) }
  end

  def of_platform?(crm_ad)
    @accounts.platform.nil? || (@accounts.platform == 'google') == (crm_ad.platform == 'google')
  end

  def spend_scope
    CrmAdSpend.where(account_id: @account.id, ad_account_id: @accounts.ids, date: @period.dates)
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
      whole, by_adset = campaign_rows.partition { |row| row[:external_id] == whole_campaign_id(row) }
      adsets = grouped(by_adset, :external_adset_id, :adset_name) { |adset_rows| { ads: sorted(adset_rows).map { |row| ad_data(row) } } }
      { platform: campaign_rows.first[:place][:platform], crm_ad_id: whole.first&.dig(:crm_ad)&.id, adsets: adsets }
    end
  end

  # Google gives some campaigns only as a whole (Crm::AdSpend::GoogleSource).
  def whole_campaign_id(row)
    Crm::AdSpend::GoogleSource.campaign_ad_id(row[:place][:external_campaign_id])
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
