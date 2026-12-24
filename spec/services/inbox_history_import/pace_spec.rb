require 'rails_helper'

RSpec.describe InboxHistoryImport::Pace do
  let(:waits) { [] }
  let(:now) { [Time.zone.parse('2026-12-24T12:00:00Z')] }
  let(:sleeper) do
    lambda { |seconds|
      waits << seconds
      now[0] += seconds
    }
  end
  let(:name) { "teste-#{SecureRandom.hex(6)}" }
  let(:pace) { build_pace }

  after do
    Redis::Alfred.with { |conn| conn.keys("INBOX_HISTORY_IMPORT::PACE::#{name}::*").each { |key| conn.del(key) } }
  end

  def build_pace(**)
    described_class.new(name: name, clock: -> { now[0] }, sleeper: sleeper, **)
  end

  it 'keeps the default of 60 calls a minute and 3,000 an hour, downloads counted with the calls' do
    expect(pace.limits).to eq(per_minute: 60, per_hour: 3000, per_day: nil, download_per_minute: nil)

    30.times { pace.throttle! }
    31.times { pace.throttle!(:download) }

    expect(waits.size).to eq(1)
    expect(waits.first).to be_within(0.01).of(60)
  end

  it 'reads the pace from the environment' do
    with_modified_env RITMO_POR_MIN: '120', RITMO_POR_HORA: '12000' do
      121.times { pace.throttle! }

      expect(pace.limits).to include(per_minute: 120, per_hour: 12_000)
      expect(waits.size).to eq(1)
    end
  end

  it 'changes the pace of a running process with the saved settings, over the environment' do
    with_modified_env RITMO_POR_MIN: '60' do
      60.times { pace.throttle! }
      described_class.new(name: name).update!(per_minute: 120)
      60.times { pace.throttle! }

      expect(waits).to be_empty
      pace.throttle!
      expect(waits.size).to eq(1)
    end
  end

  it 'never goes above the ceilings of the source' do
    pace.update!(per_minute: 500, per_hour: 50_000, per_day: 900_000, download_per_minute: 1000)

    expect(pace.limits).to eq(per_minute: 240, per_hour: 12_000, per_day: 100_000, download_per_minute: 120)
  end

  it 'shares the limit between the processes of the same key' do
    other = build_pace
    pace.update!(per_minute: 240)

    120.times { pace.throttle! }
    120.times { other.throttle! }
    other.throttle!

    expect(waits.size).to eq(1)
    expect(waits.first).to be_within(0.01).of(60)
  end

  it 'keeps under the hourly limit' do
    pace.update!(per_minute: 240, per_hour: 300)

    301.times { pace.throttle! }

    expect(waits.sum).to be_within(0.01).of(3600)
  end

  it 'gives the downloads a budget of their own when it is set' do
    pace.update!(per_minute: 60, download_per_minute: 120)

    60.times { pace.throttle! }
    120.times { pace.throttle!(:download) }
    expect(waits).to be_empty

    pace.throttle!(:download)
    expect(waits.size).to eq(1)
  end

  it 'drops to 60 a minute when degraded, and stops only the process asked to' do
    pace.update!(per_minute: 240)
    stopping = build_pace(stop_when_degraded: true)

    pace.degrade!('HTTP 503')

    expect(pace.limits[:per_minute]).to eq(60)
    expect { stopping.throttle! }.to raise_error(InboxHistoryImport::SourceSlow, /HTTP 503/)
    expect { pace.throttle! }.not_to raise_error

    pace.clear_degraded!
    expect(pace.limits[:per_minute]).to eq(240)
  end

  it 'degrades after slow answers in a row' do
    slow = build_pace(slow_seconds: 30)

    2.times { slow.answered_in(31) }
    slow.answered_in(1)
    2.times { slow.answered_in(31) }
    expect(slow.degraded).to be_nil

    slow.answered_in(31)
    expect(slow.degraded).to include('3 respostas acima de 30 s')
  end

  it 'shows the limits and the calls taken, with no data of the calls' do
    3.times { pace.throttle! }

    expect(pace.status).to include(chave: name, degradado: nil)
    expect(pace.status[:usados]).to include(per_minute: 3, per_hour: 3, download_per_minute: 0)
  end
end
