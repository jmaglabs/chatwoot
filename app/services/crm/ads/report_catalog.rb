# Where each ad lives (campaign and ad set) and its names, from its latest day
# with spend, whatever the period (Crm::Ads::Report).
class Crm::Ads::ReportCatalog
  COLUMNS = %i[external_ad_id ad_name external_adset_id adset_name external_campaign_id campaign_name ad_account_id platform].freeze
  AD_COLUMNS = %i[external_ad_id ad_name external_adset_id adset_name].freeze

  # `crm_ads`: { id on the platform => CrmAd }
  def initialize(account, external_ids, crm_ads)
    @account = account
    @external_ids = external_ids
    @crm_ads = crm_ads
  end

  # { id on the platform => place }, without the ads nobody knows.
  def perform
    places = latest(:external_ad_id, @external_ids)
    @external_ids.index_with { |id| places[id] || campaign_place(@crm_ads[id]) }.compact
  end

  # A row that counts for its campaign as a whole, with no ad of its own.
  def self.whole_campaign?(place)
    place[:external_ad_id].nil? || place[:external_ad_id] == Crm::AdSpend::GoogleSource.campaign_ad_id(place[:external_campaign_id])
  end

  private

  # A tracked link can know the campaign and not the ad, or an ad that Google
  # gives no spend for.
  def campaign_place(crm_ad)
    campaigns[crm_ad.external_campaign_id]&.except(*AD_COLUMNS) if crm_ad&.external_campaign_id
  end

  def campaigns
    @campaigns ||= latest(:external_campaign_id, @crm_ads.values.filter_map(&:external_campaign_id).uniq, platform: 'google')
  end

  def latest(key, ids, **)
    return {} if ids.empty?

    CrmAdSpend.where(account_id: @account.id, **).where(key => ids)
              .select("DISTINCT ON (#{key}) *").order(key, date: :desc, id: :desc)
              .to_h { |row| [row[key], row.slice(*COLUMNS).symbolize_keys] }
  end
end
