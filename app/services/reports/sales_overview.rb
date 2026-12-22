# Numbers of the "Vendas" report: the funnels (cards, won and lost), the leads
# (who became one, from where, and how many reached a funnel or a sale) and a
# summary of the ads. Everything comes from the CRM tables of the account.
#
#   totals    cards created in the period, open right now, won and lost in the
#             period, win rate (won / won + lost) and average days to win
#   funnels   the same per funnel, with the cards of each stage right now and the
#             stage conversion of Crm::Funnels::MetricsService (first MAX_FUNNELS)
#   leads     contacts marked as lead in the period (still marked), by origin,
#             by rule and by lead source, how many have a card / a won card and
#             how many became customers (also by origin); `pipeline` is about
#             the open leads right now: next step overdue or missing, and the
#             estimated value (all and the part expected to close in 30 days)
#   ads       totals of Crm::Ads::Metrics for the period; nil when the account
#             never received a click from an ad
#   ad_spend  spend, sold value and return of the ads per currency, for
#             administrators only (`with_money`); [] without ad accounts
#   daily     leads, cards created and cards won per day
class Reports::SalesOverview
  PERIODS = Crm::Funnels::MetricsService::ALLOWED_DAYS
  DEFAULT_PERIOD = Crm::Funnels::MetricsService::DEFAULT_DAYS
  MAX_FUNNELS = 10
  MAX_ORIGINS = 20
  PIPELINE_DAYS = 30

  def self.period(value)
    days = Integer(value, exception: false)
    PERIODS.include?(days) ? days : DEFAULT_PERIOD
  end

  def initialize(account:, days: DEFAULT_PERIOD, time_zone: nil, with_money: false)
    @account = account
    @days = self.class.period(days)
    @zone = ActiveSupport::TimeZone[time_zone.to_s] || ActiveSupport::TimeZone['UTC']
    @since = @days.days.ago
    @with_money = with_money
  end

  def perform
    {
      days: @days,
      since: @since.iso8601,
      totals: totals,
      funnels_count: funnels.count,
      funnels: funnel_rows,
      leads: leads,
      ads: ads,
      ad_spend: @with_money ? Crm::Ads::Report.money_summaries(@account, days: @days) : [],
      daily: daily
    }
  end

  private

  def totals
    won = closed_tasks(:won)
    lost_count = closed_tasks(:lost).count
    won_count = won.count
    avg_to_win = won.average(Arel.sql('EXTRACT(EPOCH FROM (crm_tasks.closed_at - crm_tasks.created_at))'))
    {
      created: tasks.where(created_at: @since..).count,
      open: tasks.open_tasks.count,
      won: won_count,
      lost: lost_count,
      win_rate: percentage(won_count, won_count + lost_count),
      avg_time_to_win: avg_to_win&.to_f&.round
    }
  end

  def funnel_rows
    shown = funnels.order(Arel.sql('lower(name)'), :id).limit(MAX_FUNNELS).includes(:stages).to_a
    created_by = tasks.where(funnel_id: shown.map(&:id), created_at: @since..).group(:funnel_id).count
    shown.map do |funnel|
      metrics = Crm::Funnels::MetricsService.new(funnel: funnel, days: @days).perform
      funnel_row(funnel, metrics, created_by[funnel.id] || 0)
    end
  end

  def funnel_row(funnel, metrics, created)
    stage_metrics = metrics[:stages].index_by { |row| row[:id] }
    {
      id: funnel.id, name: funnel.name, created: created, open: metrics[:open_tasks],
      won: metrics[:won_count], lost: metrics[:lost_count], win_rate: metrics[:win_rate],
      avg_time_to_win: metrics[:avg_time_to_win], bottleneck_stage_id: metrics[:bottleneck_stage_id],
      stages: funnel.stages.map do |stage|
        { id: stage.id, name: stage.name, color: stage.color, kind: stage.kind }.merge(stage_metrics.fetch(stage.id, {}).except(:id))
      end
    }
  end

  def leads
    {
      total: marks.count,
      with_deal: marks.where("EXISTS (#{tasks_of_mark_sql})").count,
      won: marks.where("EXISTS (#{tasks_of_mark_sql} AND #{won_stage_sql})").count,
      by_origin: CrmLeadMark::ORIGINS.index_with(0).merge(marks.group(:origin).count),
      **lead_breakdowns,
      **lead_customers,
      pipeline: lead_pipeline
    }
  end

  def lead_breakdowns
    {
      by_rule: named_counts(marks.where(origin: 'rule').group(:rule_id).count, CrmLeadRule),
      by_source: named_counts(marks.where(origin: 'lead_source').group(:lead_source_id).count, CrmLeadSource)
    }
  end

  def lead_customers
    customers = marks.where(status: 'customer')
    { customers: customers.count, customers_by_origin: CrmLeadMark::ORIGINS.index_with(0).merge(customers.group(:origin).count) }
  end

  def lead_pipeline
    open = CrmLeadMark.where(account_id: @account.id, active: true).open_leads
    today = Time.current.in_time_zone(@zone).to_date
    {
      open: open.count, overdue: open.next_step_overdue.count, without_next_step: open.where(next_step_at: nil).count,
      estimated_cents: open.sum(:estimated_value_cents),
      closing_cents: open.where(expected_close_on: today..(today + PIPELINE_DAYS)).sum(:estimated_value_cents)
    }
  end

  # [{ id:, name:, count: }] most leads first. A rule or source deleted since
  # keeps its leads under id nil (the screen shows it as removed).
  def named_counts(counts, model)
    top = counts.sort_by { |id, count| [-count, id.to_i] }.first(MAX_ORIGINS)
    names = model.where(account_id: @account.id, id: top.filter_map(&:first)).pluck(:id, :name).to_h
    top.map { |id, count| { id: names.key?(id) ? id : nil, name: names[id], count: count } }
  end

  def ads
    return unless CrmAdClick.exists?(account_id: @account.id)

    Crm::Ads::Metrics.new(@account, since: @since).totals
                     .merge(ads: CrmAd.where(account_id: @account.id, last_seen_at: @since..).count)
  end

  # Leads, cards created and cards won per day, in the time zone of the reader.
  def daily
    first_day = @zone.today - (@days - 1)
    from = first_day.in_time_zone(@zone)
    leads_by = marks_since(from).group(day_of('crm_lead_marks.marked_at')).count
    created_by = tasks.where(created_at: from..).group(day_of('crm_tasks.created_at')).count
    won_by = closed_tasks(:won, from).group(day_of('crm_tasks.closed_at')).count
    (first_day..@zone.today).map do |date|
      { date: date.iso8601, leads: leads_by.fetch(date, 0), created: created_by.fetch(date, 0), won: won_by.fetch(date, 0) }
    end
  end

  def day_of(column)
    Arel.sql(ActiveRecord::Base.sanitize_sql_array(["date(#{column} AT TIME ZONE 'UTC' AT TIME ZONE ?)", @zone.tzinfo.name]))
  end

  def funnels
    CrmFunnel.where(account_id: @account.id)
  end

  def tasks
    CrmTask.where(account_id: @account.id)
  end

  def closed_tasks(kind, from = @since)
    tasks.where(closed_at: from..).joins(:stage).where(crm_funnel_stages: { kind: CrmFunnelStage.kinds[kind] })
  end

  def marks
    @marks ||= marks_since(@since)
  end

  def marks_since(from)
    CrmLeadMark.where(account_id: @account.id, active: true, marked_at: from..)
  end

  def tasks_of_mark_sql
    'SELECT 1 FROM crm_tasks JOIN crm_funnel_stages ON crm_funnel_stages.id = crm_tasks.stage_id ' \
      'WHERE crm_tasks.contact_id = crm_lead_marks.contact_id AND crm_tasks.account_id = crm_lead_marks.account_id'
  end

  def won_stage_sql
    "crm_funnel_stages.kind = #{CrmFunnelStage.kinds[:won].to_i}"
  end

  def percentage(part, total)
    return nil if total.to_i.zero?

    (part.to_f * 100 / total).round(1)
  end
end
