require 'rails_helper'

RSpec.describe Crm::Ai::BackgroundActivity do
  let(:account) { create(:account) }
  let(:now) { Time.utc(2026, 12, 20, 22) }

  it 'lists the runs and, per day and feature, the calls made outside a run; never customer replies' do
    run = create(:crm_ai_background_run, account: account, started_at: now - 2.hours, finished_at: now - 2.hours + 90.seconds,
                                         input_tokens: 500, cost_cents: 1.5, details: { 'knowledge' => 1 })
    create(:crm_ai_usage, account: account, feature: 'self_learning', background_run_id: run.id, created_at: now - 2.hours)
    create(:crm_ai_usage, account: account, feature: 'conversation_classifier', created_at: now - 3.hours, cost_cents: 0.2)
    create(:crm_ai_usage, account: account, feature: 'conversation_classifier', created_at: now - 1.hour, cost_cents: 0.3,
                          status: 'error', error_code: 'timeout')
    create(:crm_ai_usage, account: account, feature: 'conversation_classifier', created_at: now - 1.hour, status: 'pending')
    create(:crm_ai_usage, account: account, feature: 'agent', created_at: now - 1.hour)
    create(:crm_ai_usage, account: account, feature: 'router', created_at: now - 1.hour)
    create(:crm_ai_background_run, started_at: now - 1.hour)

    rows = described_class.new(account, now: now).rows

    expect(rows.pluck(:key)).to eq(["run-#{run.id}", 'calls-conversation_classifier-2026-12-20'])
    expect(rows.first).to include(kind: 'self_learning', status: 'ok', duration_seconds: 90, items_processed: 4, items_created: 1,
                                  input_tokens: 500, cost_cents: 1.5, details: { 'knowledge' => 1 })
    expect(rows.second).to include(grouped: true, kind: 'conversation_classifier', status: 'ok', calls: 2, failed_calls: 1,
                                   items_processed: 2, input_tokens: 2_000, output_tokens: 400, day: '2026-12-20')
    expect(rows.second[:cost_cents]).to be_within(0.0001).of(0.5)
  end

  it 'says why a run stopped, how many it could not read and the most common reason' do
    run = create(:crm_ai_background_run, account: account, started_at: now - 1.hour, calls: 5, failed_calls: 3,
                                         details: { 'failed' => 3, 'stopped' => 1, 'stopped_payment_required' => 1 })
    %w[timeout payment_required payment_required].each do |code|
      create(:crm_ai_usage, account: account, feature: 'self_learning', background_run_id: run.id, status: 'error', error_code: code)
    end
    create(:crm_ai_background_run, account: account, started_at: now - 2.hours, details: {})

    stopped, whole = described_class.new(account, now: now).rows
    expect(stopped).to include(stopped: 'payment_required', failed: 3, failure_code: 'payment_required')
    expect(whole).to include(stopped: nil, failed: 0, failure_code: nil)
  end

  it 'says how many conversations got no rating and why' do
    without = { 'no_customer' => 3, 'errors' => 2, 'error_reasons' => { 'truncated' => 2 } }
    create(:crm_ai_background_run, account: account, started_at: now - 1.hour, details: { 'knowledge' => 1 }.merge(without))
    create(:crm_ai_background_run, account: account, started_at: now - 2.hours, details: {})

    expect(described_class.new(account, now: now).rows.pluck(:without_score)).to eq([without, {}])
  end

  it 'filters by kind and by a day in the account time zone' do
    # 2026-12-20 01:00 UTC is still the 19th in Sao Paulo.
    late = create(:crm_ai_background_run, account: account, started_at: Time.utc(2026, 12, 20, 1))
    today = create(:crm_ai_background_run, account: account, started_at: Time.utc(2026, 12, 20, 12))
    coach = create(:crm_ai_background_run, account: account, kind: 'instruction_coach', started_at: Time.utc(2026, 12, 20, 12))
    create(:crm_ai_usage, account: account, feature: 'classify_reply', created_at: Time.utc(2026, 12, 20, 2))

    day19 = described_class.new(account, date: '2026-12-19', now: now).rows
    expect(day19.pluck(:key)).to eq(['calls-classify_reply-2026-12-19', "run-#{late.id}"])

    learning = described_class.new(account, kind: 'self_learning', date: '2026-12-20', now: now).rows
    expect(learning.pluck(:key)).to eq(["run-#{today.id}"])

    expect(described_class.new(account, kind: 'instruction_coach', now: now).rows.pluck(:key)).to eq(["run-#{coach.id}"])
    expect(described_class.new(account, now: now).kinds).to eq(%w[classify_reply instruction_coach self_learning])
  end

  it 'uses the last 7 days unless another period or a valid day is given' do
    old = create(:crm_ai_background_run, account: account, started_at: now - 10.days)
    create(:crm_ai_background_run, account: account, started_at: now - 40.days)

    expect(described_class.new(account, now: now).rows).to be_empty
    expect(described_class.new(account, date: '2026-02-31', now: now).rows).to be_empty
    expect(described_class.new(account, days: 30, now: now).rows.pluck(:key)).to eq(["run-#{old.id}"])
  end
end
