# The report of clicks of the short links of an account: the last `days` days, today included, in
# the time zone of who reads it. Optionally of one link or of one campaign.
#
# It counts the openings kept in short_link_clicks (ShortLinkClick::KEPT_FOR) of the links the
# account has: the ones of a deleted link are out at once, before they leave the table. The total
# of each link, which never leaves, is ShortLink#clicks_count.
class ShortLinks::Report
  DEFAULT_DAYS = 30
  MAX_DAYS = ShortLinkClick::KEPT_FOR.in_days.to_i
  TOP = 10
  MOST = Arel.sql('COUNT(*) DESC')

  def initialize(account, params)
    @account = account
    days = params[:days].to_s.to_i
    @days = days.positive? ? days.clamp(1, MAX_DAYS) : DEFAULT_DAYS
    @zone = ActiveSupport::TimeZone[params[:timezone].to_s] || ActiveSupport::TimeZone['UTC']
    @link_id = params[:short_link_id].presence && params[:short_link_id].to_s.to_i
    @campaign = params[:campaign].to_s.delete("\0").presence
  end

  def to_h
    {
      days: @days, since: range.first.to_i, until: range.last.to_i, total: clicks.count,
      by_day: by_day, sources: sources, devices: devices, links: top_links, campaigns: top_campaigns
    }
  end

  private

  def range
    @range ||= begin
      now = @zone.now
      (now.beginning_of_day - (@days - 1).days)..now
    end
  end

  def clicks
    links = @account.short_links
    links = links.where(id: @link_id) if @link_id
    links = links.where(utm_campaign: @campaign) if @campaign
    ShortLinkClick.where(account_id: @account.id, created_at: range, short_link_id: links.select(:id))
  end

  def by_day
    clicks.group_by_day(:created_at, range: range, time_zone: @zone).count.map { |day, count| { date: day.iso8601, clicks: count } }
  end

  # The sites the openings came from. Without a host: typed, or opened from an app, which does not tell.
  def sources
    clicks.group(:referrer_host).order(MOST, :referrer_host).limit(TOP).count.map { |host, count| { host: host, clicks: count } }
  end

  def devices
    counted = clicks.group(:device).count
    ShortLinkClick::DEVICES.map { |device| { device: device, clicks: counted.fetch(device, 0) } }
  end

  def top_links
    counted = clicks.group(:short_link_id).order(MOST, :short_link_id).limit(TOP).count
    found = @account.short_links.where(id: counted.keys).index_by(&:id)
    counted.filter_map do |id, count|
      link = found[id]
      link && { id: id, slug: link.slug, title: link.title, short_url: link.short_url, clicks: count }
    end
  end

  def top_campaigns
    clicks.joins(:short_link).where.not(short_links: { utm_campaign: nil })
          .group('short_links.utm_campaign').order(MOST, 'short_links.utm_campaign').limit(TOP).count
          .map { |name, count| { name: name, clicks: count } }
  end
end
