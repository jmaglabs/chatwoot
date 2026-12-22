# Turns the MET Norway timeseries (UTC, hourly for about 2 days, then every 6 hours, about 9 days)
# into what the Visão geral shows: today and the next days, in the place's time zone.
#
# - now: the hour of the series that has started (else the first one) (temperature and the next hour symbol);
# - each day: lowest and highest temperature (instant values plus the 6-hour min/max), rain
#   amount (mm) and the symbol of the day (the 12 hours from 06:00, else the nearest 6 hours);
# - chance of rain: MET only sends it for the Nordic region; elsewhere it is nil.
class Integrations::WeatherForecast::Summary
  NEXT_DAYS = 7
  PERIOD_BLOCKS = %w[next_1_hours next_6_hours next_12_hours].freeze

  def initialize(data, timezone:, now: Time.current)
    @series = Array(data.dig('properties', 'timeseries'))
    @zone = ActiveSupport::TimeZone[timezone.to_s] || ActiveSupport::TimeZone['UTC']
    @now = now.in_time_zone(@zone)
    @updated_at = data.dig('properties', 'meta', 'updated_at')
  end

  def as_json(*)
    days = build_days
    today = days.find { |day| day[:date] == @now.to_date.iso8601 }
    {
      updated_at: @updated_at,
      timezone: @zone.tzinfo.name,
      current: current,
      today: today,
      days: days.select { |day| day[:date] > @now.to_date.iso8601 }.first(NEXT_DAYS)
    }
  end

  private

  def entries
    @entries ||= @series.filter_map do |item|
      time = Time.zone.parse(item['time'].to_s)&.in_time_zone(@zone)
      time && item['data'].is_a?(Hash) ? { time: time, data: item['data'] } : nil
    end
  end

  def current
    entry = entries.select { |item| item[:time] <= @now }.max_by { |item| item[:time] } || entries.first
    return if entry.nil?

    data = entry[:data]
    {
      time: entry[:time].iso8601,
      temperature: data.dig('instant', 'details', 'air_temperature'),
      symbol: symbol_of(data, PERIOD_BLOCKS)
    }
  end

  def build_days
    entries.group_by { |item| item[:time].to_date }.sort.filter_map do |date, items|
      next if date < @now.to_date

      build_day(date, items.sort_by { |item| item[:time] })
    end
  end

  def build_day(date, items)
    items = remaining(items) if date == @now.to_date
    temps = temperatures(items)
    return if temps.empty?

    {
      date: date.iso8601,
      symbol: day_symbol(items),
      min: temps.min.round,
      max: temps.max.round,
      precipitation_mm: precipitation(items),
      precipitation_probability: probability(items)
    }
  end

  # Today: from the current hour on (the hours already gone are not in the series anyway).
  def remaining(items)
    left = items.select { |item| item[:time] >= @now.beginning_of_hour }
    left.presence || items.last(1)
  end

  def temperatures(items)
    items.flat_map do |item|
      data = item[:data]
      [
        data.dig('instant', 'details', 'air_temperature'),
        data.dig('next_6_hours', 'details', 'air_temperature_min'),
        data.dig('next_6_hours', 'details', 'air_temperature_max')
      ]
    end.compact.map(&:to_f)
  end

  # Hourly values where the series is hourly, else the 6-hour blocks that start that day.
  def precipitation(items)
    hourly = items.filter_map { |item| item[:data].dig('next_1_hours', 'details', 'precipitation_amount') }
    total = if hourly.size >= items.size - 1 && hourly.any?
              hourly.sum
            else
              six_hour_blocks(items).sum { |item| item[:data].dig('next_6_hours', 'details', 'precipitation_amount').to_f }
            end
    total.to_f.round(1)
  end

  def six_hour_blocks(items)
    blocks = []
    items.each do |item|
      next unless item[:data].dig('next_6_hours', 'details')
      next if blocks.any? && item[:time] < blocks.last[:time] + 6.hours

      blocks << item
    end
    blocks
  end

  def probability(items)
    values = items.flat_map do |item|
      PERIOD_BLOCKS.map { |block| item[:data].dig(block, 'details', 'probability_of_precipitation') }
    end.compact
    values.max&.round
  end

  def day_symbol(items)
    morning = items.find { |item| item[:time].hour == 6 && symbol_of(item[:data], %w[next_12_hours]) }
    return symbol_of(morning[:data], %w[next_12_hours]) if morning

    with_symbol = items.select { |item| symbol_of(item[:data], %w[next_6_hours next_1_hours]) }
    nearest = with_symbol.min_by { |item| (item[:time].hour - 12).abs }
    nearest && symbol_of(nearest[:data], %w[next_6_hours next_1_hours])
  end

  def symbol_of(data, blocks)
    blocks.lazy.map { |block| data.dig(block, 'summary', 'symbol_code') }.find(&:present?)
  end
end
