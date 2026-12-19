require 'rails_helper'

RSpec.describe Crm::Ai::Budget do
  let(:account) { create(:account) }
  let(:setting) { create(:crm_ai_setting, :active, account: account, monthly_budget_cents: 10_000, alert_threshold_percent: 80) }

  def spend(cents, at:, on: account)
    create(:crm_ai_usage, account: on, cost_cents: cents, created_at: at)
  end

  def budget_at(time)
    described_class.new(account, settings: setting, now: time)
  end

  it 'does not limit calls without a budget (the account pays its own key)' do
    budget = described_class.new(account)

    expect(budget.budget_cents).to be_nil
    expect(budget.allowed?(1_000_000)).to be(true)
    expect(budget.remaining_cents).to be_nil
    expect(budget.percent_used).to be_nil
    expect(budget.threshold_reached?).to be(false)
  end

  it 'sums the spending of the account in the current month' do
    now = Time.zone.parse('2026-12-16 15:00 -03:00')
    spend(2_500.5, at: now - 1.day)
    spend(1_000, at: now - 1.month)
    spend(9_999, at: now, on: create(:account))
    budget = budget_at(now)

    expect(budget.spent_this_month_cents).to eq(BigDecimal('2500.5'))
    expect(budget.remaining_cents).to eq(BigDecimal('7499.5'))
    expect(budget.percent_used).to eq(25.0)
    expect(budget.allowed?).to be(true)
    expect(budget.allowed?(7_499.5)).to be(true)
    expect(budget.allowed?(7_500)).to be(false)
  end

  it 'blocks once the budget is used up' do
    now = Time.zone.parse('2026-12-16 15:00 -03:00')
    spend(10_000, at: now)
    budget = budget_at(now)

    expect(budget.allowed?).to be(true)
    expect(budget.allowed?(0.000001)).to be(false)
    expect(budget.remaining_cents).to eq(0)
    expect(budget.percent_used).to eq(100.0)
  end

  describe 'month boundaries' do
    it 'uses the calendar month of Sao Paulo by default' do
      expect(budget_at(Time.current).timezone).to eq('America/Sao_Paulo')
      # 2026-12-01 01:00 UTC is still November 30 in Sao Paulo (UTC-3).
      spend(3_000, at: Time.utc(2026, 12, 1, 1, 0))
      spend(1_000, at: Time.utc(2026, 12, 1, 3, 0))

      expect(budget_at(Time.utc(2026, 11, 30, 20)).spent_this_month_cents).to eq(3_000)
      expect(budget_at(Time.utc(2026, 12, 15)).spent_this_month_cents).to eq(1_000)
    end

    it 'follows the account reporting time zone' do
      account.update!(reporting_timezone: 'Asia/Tokyo')
      # 2026-11-30 16:00 UTC is already December 1 in Tokyo (UTC+9).
      spend(3_000, at: Time.utc(2026, 11, 30, 16, 0))
      spend(1_000, at: Time.utc(2026, 11, 30, 14, 0))
      budget = budget_at(Time.utc(2026, 12, 10))

      expect(budget.timezone).to eq('Asia/Tokyo')
      expect(budget.month_range.begin).to eq(Time.find_zone('Asia/Tokyo').local(2026, 12, 1))
      expect(budget.spent_this_month_cents).to eq(3_000)
    end

    it 'falls back to Sao Paulo when the account time zone is unknown' do
      account.reporting_timezone = 'Mars/Olympus'

      expect(described_class.timezone_for(account)).to eq('America/Sao_Paulo')
    end

    it 'starts a new month with the full budget' do
      spend(10_000, at: Time.utc(2026, 11, 15))

      expect(budget_at(Time.utc(2026, 11, 20)).allowed?(1)).to be(false)
      expect(budget_at(Time.utc(2026, 12, 2)).allowed?(1)).to be(true)
    end
  end

  describe 'the alerts of the administrators' do
    let(:now) { Time.zone.parse('2026-12-16 15:00 -03:00') }

    def alerts
      CrmAiBudgetAlert.where(account: account).order(:id)
    end

    it 'does nothing below the threshold, even when the rounded percent shows 80%' do
      spend(7_999.99, at: now)
      budget = budget_at(now)

      expect(budget.percent_used).to eq(80.0)
      expect(budget.threshold_reached?).to be(false)
      expect(budget.check_threshold!).to be(false)
      expect(alerts).to be_empty
    end

    it 'alerts once per month and level' do
      spend(8_000, at: now)

      expect(budget_at(now).check_threshold!).to be(true)
      expect(alerts.sole).to have_attributes(month: Date.new(2026, 12, 1), percent: 80, budget_cents: 10_000, spent_cents: 8_000)

      spend(1_000, at: now + 1.hour)
      expect(budget_at(now + 1.hour).check_threshold!).to be(false)
      spend(1_000, at: now + 2.hours)
      expect(budget_at(now + 2.hours).check_threshold!).to be(true)
      expect(budget_at(now + 3.hours).limit_reached!).to be(false)
      expect(alerts.pluck(:percent)).to eq([80, 100])
    end

    it 'alerts again in the next month' do
      spend(8_000, at: now)
      budget_at(now).check_threshold!

      next_month = Time.zone.parse('2027-01-05 10:00 -03:00')
      spend(9_000, at: next_month)
      expect(budget_at(next_month).check_threshold!).to be(true)
      expect(alerts.last).to have_attributes(month: Date.new(2027, 1, 1), percent: 80)
    end

    it 'alerts again for a new limit, and closes the alerts of the old one' do
      spend(8_000, at: now)
      budget_at(now).check_threshold!
      setting.assign_budget(9_000, 80).save!

      expect(alerts.sole.acknowledged_at).to be_present
      expect(budget_at(now).check_threshold!).to be(true)
      expect(alerts.last).to have_attributes(budget_cents: 9_000, acknowledged_at: nil)
    end

    it 'alerts when the limit stops a call, a little below 100%' do
      spend(9_999, at: now)

      expect(budget_at(now).limit_reached!).to be(true)
      expect(budget_at(now).limit_reached!).to be(false)
      expect(alerts.sole.percent).to eq(100)
    end

    it 'does not alert for unsaved settings' do
      budget = described_class.new(account, settings: build(:crm_ai_setting, :active, account: account), now: now)
      spend(9_000, at: now)

      expect(budget.check_threshold!).to be(false)
      expect(alerts).to be_empty
    end
  end
end
