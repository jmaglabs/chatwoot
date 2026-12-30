# What people did in a profile in the last days, day by day, and in the same number of days before.
# https://developers.google.com/my-business/reference/performance/rest/v1/locations/fetchMultiDailyMetricsTimeSeries
class GoogleBusiness::Performance
  METRICS = {
    views_search: %w[BUSINESS_IMPRESSIONS_DESKTOP_SEARCH BUSINESS_IMPRESSIONS_MOBILE_SEARCH],
    views_maps: %w[BUSINESS_IMPRESSIONS_DESKTOP_MAPS BUSINESS_IMPRESSIONS_MOBILE_MAPS],
    calls: %w[CALL_CLICKS], directions: %w[BUSINESS_DIRECTION_REQUESTS], website: %w[WEBSITE_CLICKS],
    messages: %w[MESSAGING_CLICKS], bookings: %w[BUSINESS_BOOKINGS], menu: %w[BUSINESS_FOOD_MENU_CLICKS]
  }.freeze
  PERIODS = [7, 30, 90].freeze
  # Google counts a day some days later. Until then it comes with nothing, as a day that really had nothing.
  LATE = 6

  # today: on the clock of the account.
  pattr_initialize :google, :location_name, [:days!, :today!]

  def payload
    {
      days: days, from: from, to: to, totals: totals(from..to), previous: totals((from - days)..(from - 1)),
      daily: (from..to).map { |date| { date: date, **on(date) } }
    }
  end

  private

  def yesterday
    today - 1
  end

  def from
    to - days + 1
  end

  # The last day that Google counted.
  def to
    @to ||= (0...LATE).map { |back| yesterday - back }.find { |date| on(date).values.any?(&:positive?) } || (yesterday - LATE)
  end

  def totals(dates)
    METRICS.keys.index_with { |name| dates.sum { |date| on(date)[name] } }
  end

  def on(date)
    METRICS.transform_values { |metrics| metrics.sum { |metric| counts.dig(metric, date).to_i } }
  end

  # { 'CALL_CLICKS' => { date => 3 } }
  def counts
    @counts ||= series.to_h do |serie|
      values = Array(serie.dig('timeSeries', 'datedValues')).grep(Hash)
      [serie['dailyMetric'], values.to_h { |value| [date(value['date']), value['value'].to_i] }]
    end
  end

  def series
    first = yesterday - LATE - (days * 2) + 1
    answer = google.performance(location_name, METRICS.values.flatten, from: first, to: yesterday)
    Array(answer['multiDailyMetricTimeSeries']).grep(Hash).flat_map { |group| Array(group['dailyMetricTimeSeries']).grep(Hash) }
  end

  def date(parts)
    parts = parts.to_h.values_at('year', 'month', 'day').map(&:to_i)
    Date.new(*parts) if Date.valid_date?(*parts)
  end
end
