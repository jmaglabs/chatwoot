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

  it 'counts a phone call once: reading it, not turning its recording into text' do
    audit = run_of('daily_audit')
    %w[audio_transcription daily_audit].each { |feature| call(feature, background_run_id: audit.id) }

    expect(described_class.new(account, run: audit).left).to eq(9)
  end

  it 'counts the calls of a batch cut short by a deploy, not saved in the run yet' do
    learning = run_of('self_learning', items_processed: 0)
    9.times { call('self_learning', background_run_id: learning.id) }

    expect(described_class.new(account, run: learning).left).to eq(1)
  end

  def review_at(time, calls)
    run = run_of('instruction_coach', started_at: time)
    calls.times { call('instruction_coach', background_run_id: run.id, created_at: time) }
  end

  it 'counts the latest review, whatever the time of the reading' do
    review_at(now - 44.hours - 20.minutes, 4)
    review_at(now - 20.hours - 20.minutes, 5)

    expect(described_class.new(account, run: run_of('daily_audit')).left).to eq(5)
  end

  it 'counts one review, not two, right after the one of the day' do
    review_at(now - 23.hours - 59.minutes, 5)
    review_at(now - 1.minute, 2)

    expect(described_class.new(account, run: run_of('self_learning')).left).to eq(8)
  end

  it 'counts the tries of a review that failed, and not one of the day before' do
    review_at(now - 10.minutes, 3)
    review_at(now - 5.minutes, 2)
    expect(described_class.new(account, run: run_of('daily_audit')).left).to eq(5)

    CrmAiBackgroundRun.where(kind: 'instruction_coach').find_each { |run| run.update!(started_at: now - 25.hours) }
    expect(described_class.new(account, run: run_of('daily_audit')).left).to eq(10)
  end

  it 'never goes below zero' do
    expect(described_class.new(account, run: run_of('self_learning', items_processed: 12)).left).to eq(0)
  end
end
