require 'rails_helper'

RSpec.describe Integrations::WeatherForecast::Summary do
  subject(:summary) { described_class.new(data, timezone: 'America/Sao_Paulo', now: now).as_json }

  # 21:00 in São Paulo (UTC-3) is 00:00 UTC of the next day.
  let(:now) { Time.utc(2026, 12, 22, 0, 30) }
  let(:start) { Time.utc(2026, 12, 22, 0, 0) }
  let(:data) { met_body(start: start) }

  it 'shows the current hour, today in the place time zone and the next 7 days' do
    expect(summary[:timezone]).to eq('America/Sao_Paulo')
    expect(summary[:current]).to include(temperature: 20.0, symbol: 'clearsky_day')
    expect(summary[:today][:date]).to eq('2026-12-21')
    expect(summary[:days].pluck(:date)).to eq(%w[2026-12-22 2026-12-23 2026-12-24 2026-12-25 2026-12-26 2026-12-27 2026-12-28])
  end

  it 'computes the lowest and highest temperature of each day, rounded' do
    day = summary[:days].first
    expect(day[:min]).to be <= day[:max]
    expect(day[:min]).to eq(19)
    expect(day[:max]).to eq(35)
  end

  it 'sums the rain of the hourly part and of the 6-hour blocks' do
    hourly_day = summary[:days].first
    expect(hourly_day[:precipitation_mm]).to eq(1.5)
    six_hour_day = summary[:days].last
    expect(six_hour_day[:precipitation_mm]).to eq(8.0)
  end

  it 'uses the 12-hour symbol from 06:00 for the day, else the nearest 6 hours' do
    expect(summary[:days].first[:symbol]).to eq('lightrainshowers_day')
    expect(summary[:today][:symbol]).to eq('partlycloudy_day')
  end

  it 'has no chance of rain outside the Nordic region and the highest chance when MET sends it' do
    expect(summary[:days].first[:precipitation_probability]).to be_nil

    nordic = described_class.new(met_body(start: start, probability: true), timezone: 'Europe/Oslo', now: now).as_json
    expect(nordic[:days].first[:precipitation_probability]).to eq(80)
  end

  it 'falls back to UTC for an unknown time zone and copes with an empty series' do
    empty = described_class.new({ 'properties' => { 'timeseries' => [] } }, timezone: 'Nowhere/City', now: now).as_json
    expect(empty).to include(timezone: 'Etc/UTC', current: nil, today: nil, days: [])
  end
end
