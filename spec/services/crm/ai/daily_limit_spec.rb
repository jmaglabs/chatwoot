require 'rails_helper'

RSpec.describe Crm::Ai::DailyLimit do
  let(:account) { create(:account) }
  let!(:setting) { create(:crm_ai_setting, :active, account: account, self_learning_daily_limit: 10) }
  let(:now) { Time.current }

  def run_of(kind, **attributes)
    CrmAiBackgroundRun.create!(account: account, kind: kind, status: 'running', started_at: now, **attributes)
  end

  def call(feature, **attributes)
    create(:crm_ai_usage, account: account, feature: feature, **attributes)
  end

  it 'has no limit when the administrator chose all the conversations' do
    setting.update!(self_learning_daily_limit: nil)

    expect(described_class.new(account)).to have_attributes(size: nil, left: nil)
  end

  it 'counts what the reading already read, whatever it read it for' do
    learning = run_of('self_learning', items_processed: 4)
    audit = run_of('daily_audit', items_processed: 9)
    3.times { call('daily_audit', background_run_id: audit.id) }
    call('daily_audit', background_run_id: audit.id, status: 'error')
    # Did not read: the account could not call the AI.
    call('daily_audit', background_run_id: audit.id, status: CrmAiUsage::BLOCKED_STATUSES.first)

    expect(described_class.new(account, run: learning).left).to eq(6)
    # The calls of the audit, not the phone calls it saves without one.
    expect(described_class.new(account, run: audit).left).to eq(6)
    expect(described_class.new(account, run: CrmAiBackgroundRun.new(account: account, kind: 'daily_audit', started_at: now)).left).to eq(10)
  end

  it 'counts the conversations reviewed the same day, not the ones of the day before' do
    2.times { call('instruction_coach', created_at: now - 19.hours) }
    call('instruction_coach', created_at: now - 24.hours)
    create(:crm_ai_usage, feature: 'instruction_coach', created_at: now - 1.hour)

    expect(described_class.new(account, run: run_of('daily_audit')).left).to eq(8)
  end

  it 'never goes below zero' do
    expect(described_class.new(account, run: run_of('self_learning', items_processed: 12)).left).to eq(0)
  end
end
