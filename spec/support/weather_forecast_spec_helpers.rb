# Fictitious MET Norway Locationforecast answers for the weather forecast specs.
module WeatherForecastSpecHelpers
  # Hourly entries for `hourly` hours from `start`, then every 6 hours until `days` days later,
  # as MET sends them (UTC). Temperatures follow the hour; rain only at 15:00 UTC.
  def met_timeseries(start:, hourly: 60, days: 9, probability: false)
    times = (0...hourly).map { |i| start + i.hours }
    last = times.last
    times += (1..((days * 24) - hourly) / 6).map { |i| last + (i * 6).hours }
    times.each_with_index.map do |time, index|
      hourly_entry = index < hourly - 1
      met_entry(time, hourly_entry: hourly_entry, probability: probability, last: index == times.size - 1)
    end
  end

  def met_entry(time, hourly_entry:, probability:, last: false)
    temperature = 20 + (time.hour / 2.0)
    data = { 'instant' => { 'details' => { 'air_temperature' => temperature } } }
    return { 'time' => time.utc.iso8601, 'data' => data } if last

    rain = time.hour == 15 ? 1.5 : 0.0
    details1 = { 'precipitation_amount' => rain }
    details1['probability_of_precipitation'] = rain.positive? ? 80.0 : 10.0 if probability
    data['next_1_hours'] = { 'summary' => { 'symbol_code' => rain.positive? ? 'rain' : 'clearsky_day' }, 'details' => details1 } if hourly_entry
    data['next_6_hours'] = {
      'summary' => { 'symbol_code' => 'partlycloudy_day' },
      'details' => { 'air_temperature_min' => temperature - 1, 'air_temperature_max' => temperature + 3, 'precipitation_amount' => 2.0 }
    }
    data['next_12_hours'] = { 'summary' => { 'symbol_code' => 'lightrainshowers_day' }, 'details' => {} }
    { 'time' => time.utc.iso8601, 'data' => data }
  end

  def met_body(start:, **)
    {
      'type' => 'Feature',
      'properties' => { 'meta' => { 'updated_at' => start.utc.iso8601 }, 'timeseries' => met_timeseries(start: start, **) }
    }
  end

  def clear_weather_forecast_cache
    Redis::Alfred.with { |conn| conn.keys('weather_forecast:*').each { |key| conn.del(key) } }
  end
end

RSpec.configure do |config|
  config.include WeatherForecastSpecHelpers
end
