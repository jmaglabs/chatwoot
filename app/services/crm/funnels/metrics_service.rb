# "Raio X do funil": numbers for the metrics strip and the column headers.
#
# * open_tasks: cards not in a won/lost stage (right now).
# * win_rate: won / (won + lost) among cards closed in the period.
# * avg_time_to_win: average seconds from card creation to entering the won
#   stage, for cards won in the period.
# * per stage avg_time_in_stage: average length (seconds) of the stays in the
#   stage that overlap the period; ongoing stays count until now. Only for open
#   stages, the won/lost columns keep their cards forever.
# * per stage conversion_rate: share of the cards that entered the stage in the
#   period and later reached a stage further right that is not a lost stage.
# * bottleneck_stage_id: open stage with the highest avg_time_in_stage.
class Crm::Funnels::MetricsService
  ALLOWED_DAYS = [7, 30, 90].freeze
  DEFAULT_DAYS = 30

  def initialize(funnel:, days: DEFAULT_DAYS)
    @funnel = funnel
    @days = ALLOWED_DAYS.include?(days.to_i) ? days.to_i : DEFAULT_DAYS
  end

  def perform
    @now = Time.current
    @since = @now - @days.days
    stage_rows = stages_metrics
    {
      days: @days,
      open_tasks: @funnel.tasks.open_tasks.count,
      **closing_metrics,
      bottleneck_stage_id: bottleneck(stage_rows),
      stages: stage_rows
    }
  end

  private

  def stages
    @stages ||= @funnel.stages.to_a
  end

  def closing_metrics
    closed = @funnel.tasks.where(closed_at: @since..@now).joins(:stage)
    won = closed.where(crm_funnel_stages: { kind: CrmFunnelStage.kinds[:won] })
    won_count = won.count
    lost_count = closed.where(crm_funnel_stages: { kind: CrmFunnelStage.kinds[:lost] }).count
    avg_to_win = won.average(Arel.sql('EXTRACT(EPOCH FROM (crm_tasks.closed_at - crm_tasks.created_at))'))

    {
      won_count: won_count,
      lost_count: lost_count,
      win_rate: percentage(won_count, won_count + lost_count),
      avg_time_to_win: avg_to_win&.to_f&.round
    }
  end

  def stages_metrics
    counts = @funnel.tasks.group(:stage_id).count
    averages = average_time_in_stage
    conversions = conversion_counts

    stages.map do |stage|
      entered, progressed = conversions[stage.id]
      {
        id: stage.id,
        count: counts[stage.id] || 0,
        avg_time_in_stage: stage.open? ? averages[stage.id]&.round : nil,
        conversion_rate: stage.closing? ? nil : percentage(progressed.to_i, entered.to_i)
      }
    end
  end

  def bottleneck(stage_rows)
    candidates = stage_rows.select { |row| row[:avg_time_in_stage].to_i.positive? }
    candidates.max_by { |row| row[:avg_time_in_stage] }&.dig(:id)
  end

  def average_time_in_stage
    sql = <<~SQL.squish
      WITH stays AS (
        SELECT to_stage_id AS stage_id, changed_at AS entered_at,
               LEAD(changed_at) OVER (PARTITION BY task_id ORDER BY changed_at, id) AS exited_at
        FROM crm_task_stage_changes
        WHERE funnel_id = :funnel_id
      )
      SELECT stage_id, AVG(EXTRACT(EPOCH FROM (COALESCE(exited_at, :now) - entered_at))) AS avg_seconds
      FROM stays
      WHERE entered_at <= :now AND COALESCE(exited_at, :now) >= :since
      GROUP BY stage_id
    SQL
    select_rows(sql).to_h { |row| [row['stage_id'].to_i, row['avg_seconds'].to_f] }
  end

  def conversion_counts
    sql = <<~SQL.squish
      SELECT entry.to_stage_id AS stage_id,
             COUNT(DISTINCT entry.task_id) AS entered,
             COUNT(DISTINCT CASE WHEN EXISTS (
               SELECT 1 FROM crm_task_stage_changes later
               JOIN crm_funnel_stages later_stage ON later_stage.id = later.to_stage_id
               WHERE later.task_id = entry.task_id AND later.changed_at > entry.changed_at
                 AND later_stage.position > entry_stage.position AND later_stage.kind <> :lost
             ) THEN entry.task_id END) AS progressed
      FROM crm_task_stage_changes entry
      JOIN crm_funnel_stages entry_stage ON entry_stage.id = entry.to_stage_id
      WHERE entry.funnel_id = :funnel_id AND entry.changed_at BETWEEN :since AND :now
      GROUP BY entry.to_stage_id
    SQL
    select_rows(sql).to_h { |row| [row['stage_id'].to_i, [row['entered'].to_i, row['progressed'].to_i]] }
  end

  def select_rows(sql)
    binds = { funnel_id: @funnel.id, now: @now, since: @since, lost: CrmFunnelStage.kinds[:lost] }
    ActiveRecord::Base.connection.select_all(ActiveRecord::Base.sanitize_sql_array([sql, binds])).to_a
  end

  def percentage(part, total)
    return nil if total.to_i.zero?

    (part.to_f * 100 / total).round(1)
  end
end
