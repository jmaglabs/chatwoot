require 'rails_helper'

RSpec.describe CrmSendGuard do
  let(:inbox) { create(:inbox) }
  let(:guard) { described_class.new(inbox: inbox) }

  def errors_on(attributes)
    guard.assign_attributes(attributes)
    guard.valid?
    guard.errors
  end

  it 'starts switched off with no limits, every day allowed' do
    guard.save!

    expect(guard).to have_attributes(
      enabled: false, account_id: inbox.account_id, min_interval_seconds: 0, random_delay_min_seconds: 0, random_delay_max_seconds: 0,
      window_start: nil, window_end: nil, window_days: [0, 1, 2, 3, 4, 5, 6], hourly_cap: nil, daily_cap: nil, max_bubble_chars: nil
    )
  end

  it 'has one guard per inbox' do
    guard.save!

    expect(described_class.new(inbox: inbox)).not_to be_valid
    expect(inbox.reload.crm_send_guard).to eq(guard)
  end

  it 'accepts a window across midnight' do
    expect(errors_on(window_start: '22:00', window_end: '06:00')).to be_empty
  end

  it 'validates the window times' do
    expect(errors_on(window_start: '8:00', window_end: '18:00')[:window_start]).to be_present
    expect(errors_on(window_start: '08:00', window_end: '24:00')[:window_end]).to be_present
    expect(errors_on(window_start: '08:00', window_end: '08:00')[:window_end])
      .to include(I18n.t('crm_send_guards.errors.window_same_time'))
    expect(errors_on(window_start: '08:00', window_end: nil)[:window_start])
      .to include(I18n.t('crm_send_guards.errors.window_incomplete'))
    expect(errors_on(window_start: '', window_end: '')).to be_empty
  end

  it 'validates random delays' do
    expect(errors_on(random_delay_min_seconds: 10, random_delay_max_seconds: 5)[:random_delay_max_seconds])
      .to include(I18n.t('crm_send_guards.errors.random_delay_order'))
    expect(errors_on(random_delay_min_seconds: 0, random_delay_max_seconds: 3601)[:random_delay_max_seconds]).to be_present
    expect(errors_on(random_delay_min_seconds: -1, random_delay_max_seconds: 5)[:random_delay_min_seconds]).to be_present
    expect(errors_on(random_delay_min_seconds: 5, random_delay_max_seconds: 3600)).to be_empty
  end

  it 'validates caps, interval and bubble size' do
    expect(errors_on(hourly_cap: 0)[:hourly_cap]).to be_present
    expect(errors_on(hourly_cap: 1, daily_cap: -2)[:daily_cap]).to be_present
    expect(errors_on(daily_cap: nil, min_interval_seconds: nil)[:min_interval_seconds]).to be_present
    expect(errors_on(min_interval_seconds: 30, max_bubble_chars: 79)[:max_bubble_chars]).to be_present
    expect(errors_on(max_bubble_chars: 4001)[:max_bubble_chars]).to be_present
    expect(errors_on(max_bubble_chars: 80, hourly_cap: 10, daily_cap: 100)).to be_empty
  end

  it 'validates the time zone' do
    expect(errors_on(timezone: 'Mars/Olympus')[:timezone]).to include(I18n.t('crm_send_guards.errors.timezone_invalid'))
    expect(errors_on(timezone: 'America/Sao_Paulo')).to be_empty
    expect(errors_on(timezone: 'Brasilia')).to be_empty
  end

  it 'validates and normalizes the week days' do
    expect(errors_on(window_days: [7])[:window_days]).to be_present
    expect(errors_on(window_days: [])[:window_days]).to include(I18n.t('crm_send_guards.errors.window_days_blank'))
    expect(errors_on(window_days: %w[5 1 1 3])).to be_empty
    expect(guard.window_days).to eq([1, 3, 5])
  end

  it 'refuses an inbox from another account' do
    guard.account = create(:account)

    expect(guard).not_to be_valid
    expect(guard.errors[:inbox_id]).to include(I18n.t('crm_send_guards.errors.inbox_not_in_account'))
  end

  it 'is removed with its inbox' do
    guard.save!

    inbox.destroy!

    expect(described_class.exists?(guard.id)).to be(false)
  end
end
