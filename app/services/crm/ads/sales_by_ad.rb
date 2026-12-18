# Sales of a period and the ad each one counts for. A sale is the same as in
# CRM > Metas: a card now in a won stage, closed in the period. It counts for
# the last ad its contact clicked before the sale, up to WINDOW_DAYS before, so
# one sale never counts for two ads. Sales without such a click are left out.
class Crm::Ads::SalesByAd
  WINDOW_DAYS = 90
  Sale = Struct.new(:ad_id, :date, :value_cents, :currency)

  LAST_CLICK = <<~SQL.squish.freeze
    JOIN LATERAL (
      SELECT crm_ad_clicks.ad_id FROM crm_ad_clicks
      WHERE crm_ad_clicks.account_id = crm_tasks.account_id
        AND crm_ad_clicks.contact_id = crm_tasks.contact_id
        AND crm_ad_clicks.clicked_at <= crm_tasks.closed_at
        AND crm_ad_clicks.clicked_at >= crm_tasks.closed_at - INTERVAL '#{WINDOW_DAYS} days'
      ORDER BY crm_ad_clicks.clicked_at DESC, crm_ad_clicks.id DESC
      LIMIT 1
    ) last_click ON TRUE
  SQL

  def initialize(account, period)
    @account = account
    @period = period
  end

  def perform
    CrmTask.where(account_id: @account.id).won.where(closed_at: @period.times).joins(LAST_CLICK)
           .pluck(Arel.sql('last_click.ad_id'), :closed_at, :value_cents, :currency)
           .map { |ad_id, closed_at, value, currency| Sale.new(ad_id, closed_at.in_time_zone(@period.zone).to_date, value, currency) }
  end
end
