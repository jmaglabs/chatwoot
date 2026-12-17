# How the ads of an account perform, from what happened in the account (Meta
# spend and impressions are not known here):
#   clicks    messages that came from the ad
#   contacts  different people who clicked
#   answered  conversations with a reply from the team
#   leads     clicking contacts marked as leads
#   deals     clicking contacts with a card in a funnel
#   won       clicking contacts with a card in a "won" stage
class Crm::Ads::Metrics
  FIELDS = %i[clicks contacts answered leads deals won].freeze
  DAILY_DAYS = 30

  def initialize(account, since: nil)
    @account = account
    @since = since
  end

  # { ad_id => { clicks:, contacts:, ... } } for the given ads.
  def by_ad(ad_ids)
    rows = joined(clicks.where(ad_id: ad_ids)).group('crm_ad_clicks.ad_id').pluck(Arel.sql('crm_ad_clicks.ad_id'), *selects)
    found = rows.to_h { |ad_id, *values| [ad_id, FIELDS.zip(values).to_h] }
    ad_ids.index_with { |id| found.fetch(id, empty) }
  end

  def totals
    values = joined(clicks).pick(*selects)
    FIELDS.zip(values.map(&:to_i)).to_h
  end

  # Clicks per day of the last 30 days, in the given time zone.
  def daily(crm_ad, time_zone)
    zone = ActiveSupport::TimeZone[time_zone.to_s] || ActiveSupport::TimeZone['UTC']
    first_day = zone.today - (DAILY_DAYS - 1)
    day = Arel.sql(ActiveRecord::Base.sanitize_sql_array(["date(crm_ad_clicks.clicked_at AT TIME ZONE 'UTC' AT TIME ZONE ?)", zone.tzinfo.name]))
    counts = crm_ad.clicks.where(clicked_at: first_day.in_time_zone(zone)..).group(day).count
    (first_day..zone.today).map { |date| { date: date.iso8601, clicks: counts.fetch(date, 0) } }
  end

  private

  def clicks
    scope = CrmAdClick.where(account_id: @account.id)
    @since ? scope.where(clicked_at: @since..) : scope
  end

  def joined(scope)
    scope.joins('LEFT JOIN conversations ON conversations.id = crm_ad_clicks.conversation_id')
         .joins('LEFT JOIN crm_lead_marks ON crm_lead_marks.contact_id = crm_ad_clicks.contact_id AND crm_lead_marks.active')
  end

  def selects
    contact = 'COUNT(DISTINCT crm_ad_clicks.contact_id) FILTER'
    [
      'COUNT(*)',
      'COUNT(DISTINCT crm_ad_clicks.contact_id)',
      'COUNT(DISTINCT crm_ad_clicks.conversation_id) FILTER (WHERE conversations.first_reply_created_at IS NOT NULL)',
      "#{contact} (WHERE crm_lead_marks.id IS NOT NULL)",
      "#{contact} (WHERE EXISTS (#{tasks_sql}))",
      "#{contact} (WHERE EXISTS (#{tasks_sql} AND crm_funnel_stages.kind = #{CrmFunnelStage.kinds[:won].to_i}))"
    ].map { |sql| Arel.sql(sql) }
  end

  def tasks_sql
    'SELECT 1 FROM crm_tasks JOIN crm_funnel_stages ON crm_funnel_stages.id = crm_tasks.stage_id ' \
      'WHERE crm_tasks.contact_id = crm_ad_clicks.contact_id AND crm_tasks.account_id = crm_ad_clicks.account_id'
  end

  def empty
    FIELDS.index_with(0)
  end
end
