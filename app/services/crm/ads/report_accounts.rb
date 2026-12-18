# Which ad accounts a report covers (Crm::Ads::Report): one of them, or all the
# ones of a currency, of one platform or of every platform. Values of different
# currencies are never added.
class Crm::Ads::ReportAccounts
  DEFAULT_CURRENCY = 'BRL'.freeze

  # The platform may not have said the currency yet.
  def self.currency_of(ad_account)
    ad_account.currency || DEFAULT_CURRENCY
  end

  attr_reader :platform, :chosen

  def initialize(account, platform: nil, ad_account_id: nil, currency: nil)
    @account = account
    @platform = platforms.find { |name| name == platform.to_s }
    @chosen = listed.find { |item| item.id == ad_account_id.to_i }
    @asked_currency = currency.to_s.upcase
  end

  # Platforms with an ad account, whatever the one asked for.
  def platforms
    @platforms ||= CrmAdAccount::PLATFORMS & all.map(&:platform)
  end

  def listed
    @listed ||= all.select { |item| @platform.nil? || item.platform == @platform }
  end

  def currencies
    @currencies ||= listed.map { |item| self.class.currency_of(item) }.uniq.sort
  end

  def currency
    @currency ||= if @chosen
                    self.class.currency_of(@chosen)
                  else
                    ([@asked_currency, DEFAULT_CURRENCY] & currencies).first || currencies.first || DEFAULT_CURRENCY
                  end
  end

  # The ones behind the numbers.
  def ids
    @ids ||= @chosen ? [@chosen.id] : listed.select { |item| self.class.currency_of(item) == currency }.map(&:id)
  end

  def data(zone)
    listed.map { |item| item_data(item, zone) }
  end

  private

  def all
    @all ||= CrmAdAccount.where(account_id: @account.id).order(:name, :id).to_a
  end

  def item_data(item, zone)
    {
      id: item.id, platform: item.platform, name: item.name, external_id: item.external_id, currency: self.class.currency_of(item),
      time_zone: item.time_zone, time_zone_differs: item.zone.now.utc_offset != zone.now.utc_offset,
      enabled: item.enabled, sync_status: item.sync_status, last_synced_at: item.last_synced_at&.iso8601, retry_at: item.retry_at&.iso8601,
      history_loaded: item.history_loaded?, history_from: item.history_loaded_from&.iso8601
    }
  end
end
