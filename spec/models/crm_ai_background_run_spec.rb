require 'rails_helper'

RSpec.describe CrmAiBackgroundRun do
  let(:account) { create(:account) }

  def usage(**attributes)
    create(:crm_ai_usage, account: account, feature: 'self_learning', background_run_id: described_class.current_id, **attributes)
  end

  it 'sums the calls of the run and keeps the counts the block set' do
    result = described_class.track(account: account, kind: 'self_learning') do |run|
      usage(input_tokens: 100, output_tokens: 20, cost_cents: 0.5)
      usage(status: 'error', error_code: 'timeout', input_tokens: 10, output_tokens: 0, cost_cents: 0.1)
      run.items_processed = 2
      run.items_created = 1
      run.add_detail(:knowledge)
      :done
    end
    create(:crm_ai_usage, account: account, feature: 'self_learning')

    expect(result).to eq(:done)
    expect(described_class.last).to have_attributes(
      status: 'ok', kind: 'self_learning', items_processed: 2, items_created: 1, calls: 2, failed_calls: 1,
      input_tokens: 110, output_tokens: 20, cost_cents: BigDecimal('0.6'), details: { 'knowledge' => 1 }, error_code: nil
    )
    expect(described_class.last.finished_at).to be >= described_class.last.started_at
    expect(described_class.current_id).to be_nil
  end

  it 'is an error with the last code when every call failed' do
    described_class.track(account: account, kind: 'self_learning') do |run|
      usage(status: 'error', error_code: 'rate_limited')
      run.items_processed = 1
    end

    expect(described_class.last).to have_attributes(status: 'error', error_code: 'rate_limited')
  end

  it 'says that it stopped only when it did, not when every call failed on its own' do
    described_class.track(account: account, kind: 'self_learning') { usage(status: 'error', error_code: 'unauthorized') }
    expect(described_class.last).to have_attributes(status: 'error', error_code: 'unauthorized', stopped_code: 'error')

    described_class.track(account: account, kind: 'self_learning') do |run|
      usage(status: 'error', error_code: 'unauthorized')
      run.stop!('unauthorized')
    end
    expect(described_class.last).to have_attributes(status: 'error', stopped_code: 'unauthorized')
  end

  it 'failed, and was not skipped, when no AI answered from the start' do
    described_class.track(account: account, kind: 'self_learning') do |run|
      usage(status: 'error', error_code: 'timeout')
      run.stop!('no_answer')
    end

    expect(described_class.last).to have_attributes(status: 'error', skip_reason: nil, error_code: 'timeout', stopped_code: 'no_answer')
  end

  it 'is an error when the work raised, and the error goes on' do
    expect do
      described_class.track(account: account, kind: 'self_learning') { raise ArgumentError, 'boom' }
    end.to raise_error(ArgumentError)

    expect(described_class.last).to have_attributes(status: 'error', error_code: 'internal')
    expect(described_class.current_id).to be_nil
  end

  it 'is skipped with the reason given, or when nothing was done' do
    described_class.track(account: account, kind: 'self_learning') { |run| run.skip!('off') }
    described_class.track(account: account, kind: 'instruction_coach') { nil }

    expect(described_class.order(:id).pluck(:status, :skip_reason)).to eq([%w[skipped off], %w[skipped nothing_new]])
  end

  it 'is skipped with the block of the AI when a blocked call stopped it before any work' do
    described_class.track(account: account, kind: 'self_learning') { usage(status: 'blocked_budget', cost_cents: 0) }

    expect(described_class.last).to have_attributes(status: 'skipped', skip_reason: 'blocked_budget', calls: 0)
  end

  it 'shows a run cut short long ago as an error' do
    stuck = create(:crm_ai_background_run, account: account, status: 'running', started_at: 7.hours.ago, finished_at: nil)
    stuck.update_columns(updated_at: 7.hours.ago) # rubocop:disable Rails/SkipsModelValidations
    working = create(:crm_ai_background_run, account: account, status: 'running', started_at: 1.minute.ago, finished_at: nil)
    # A long reading in batches saves each batch: it is still going.
    long = create(:crm_ai_background_run, account: account, status: 'running', started_at: 7.hours.ago, finished_at: nil)

    expect([stuck.display_status, working.display_status, long.display_status]).to eq(%w[error running running])
    expect(stuck.duration_seconds).to be_nil
  end

  it 'accepts only kinds and codes in the plain format' do
    expect(build(:crm_ai_background_run, kind: 'Web Search')).not_to be_valid
    expect(build(:crm_ai_background_run, skip_reason: 'Nope!')).not_to be_valid
    expect(build(:crm_ai_background_run, kind: 'web_search')).to be_valid
  end
end
