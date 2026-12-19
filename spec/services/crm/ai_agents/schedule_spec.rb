require 'rails_helper'

RSpec.describe Crm::AiAgents::Schedule do
  let(:account) { create(:account) }
  let(:zone) { ActiveSupport::TimeZone['America/Sao_Paulo'] }
  let(:week) { [nil] + Array.new(5) { { 'start' => '08:00', 'end' => '18:00' } } + [nil] }

  def hours(days, holidays: false)
    agent = build(:crm_ai_agent, account: account, schedule: days, closed_on_holidays: holidays)
    described_class.new(agent)
  end

  def at(text)
    zone.parse(text)
  end

  it 'is always open without a schedule' do
    expect(hours(nil).open?(at('2026-12-20 03:00'))).to be(true)
  end

  it 'opens only in the shifts, in the time zone of the account' do
    schedule = hours(week)

    expect(schedule.open?(at('2026-12-21 08:00'))).to be(true)
    expect(schedule.open?(at('2026-12-21 17:59'))).to be(true)
    expect(schedule.open?(at('2026-12-21 18:00'))).to be(false)
    expect(schedule.open?(at('2026-12-20 10:00'))).to be(false)
  end

  it 'uses the reporting time zone of the account' do
    account.update!(reporting_timezone: 'Europe/Lisbon')
    schedule = hours(week)

    expect(schedule.zone.tzinfo.name).to eq('Europe/Lisbon')
    expect(schedule.open?(ActiveSupport::TimeZone['Europe/Lisbon'].parse('2026-12-21 09:00'))).to be(true)
  end

  it 'gives the next opening and when the closed period started' do
    schedule = hours(week)

    expect(schedule.next_opening(at('2026-12-19 22:00'))).to eq(at('2026-12-21 08:00'))
    expect(schedule.closed_since(at('2026-12-19 22:00'))).to eq(at('2026-12-18 18:00'))
    expect(schedule.next_opening(at('2026-12-21 09:00'))).to eq(at('2026-12-21 09:00'))
  end

  it 'lets a shift end the next day and belong to the day it starts' do
    night = Array.new(7) { nil }
    night[5] = { 'start' => '22:00', 'end' => '02:00' } # Friday

    schedule = hours(night)
    expect(schedule.open?(at('2026-12-19 01:30'))).to be(true) # Saturday 01:30
    expect(schedule.open?(at('2026-12-19 02:00'))).to be(false)
    expect(schedule.open?(at('2026-12-18 21:59'))).to be(false)
  end

  it 'reads 00:00-00:00 as the whole day and 23:59 as midnight' do
    days = Array.new(7) { nil }
    days[1] = { 'start' => '00:00', 'end' => '00:00' }
    days[2] = { 'start' => '20:00', 'end' => '23:59' }

    schedule = hours(days)
    expect(schedule.open?(at('2026-12-21 00:00'))).to be(true)
    expect(schedule.open?(at('2026-12-21 23:59:30'))).to be(true)
    expect(schedule.open?(at('2026-12-22 23:59:30'))).to be(true)
    expect(schedule.open?(at('2026-12-23 00:00'))).to be(false)
  end

  it 'closes on national holidays only when asked' do
    christmas = at('2026-12-25 10:00') # Friday

    expect(hours(week).open?(christmas)).to be(true)
    expect(hours(week, holidays: true).open?(christmas)).to be(false)
    expect(hours(week, holidays: true).next_opening(christmas)).to eq(at('2026-12-28 08:00'))
  end

  it 'normalizes and checks the value' do
    expect(described_class.normalize({ 'days' => week })).to eq(week)
    expect(described_class.normalize([1, 2])).to be_nil
    expect(described_class.valid?(Array.new(7) { nil })).to be(false)
    expect(described_class.valid?([{ 'start' => '8:00', 'end' => '18:00' }] + Array.new(6) { nil })).to be(false)
    expect(described_class.valid?(week)).to be(true)
  end
end
