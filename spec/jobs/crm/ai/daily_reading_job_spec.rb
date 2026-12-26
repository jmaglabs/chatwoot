require 'rails_helper'

# The readers are stubs: no AI provider is called.
RSpec.describe Crm::Ai::DailyReadingJob do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:reader) { instance_double(Crm::Ai::DailyRound, perform: 0, more?: false) }

  before { allow(Crm::Ai::DailyRound).to receive(:new).and_return(reader) }

  def start
    described_class.start!(account, 'daily_audit', date: Date.new(2026, 12, 20))
  end

  it 'starts a running daily run and queues its first batch' do
    run = nil
    expect { run = start }.to have_enqueued_job(described_class).with(kind_of(Integer), 1)

    expect(run).to have_attributes(account: account, kind: 'daily_audit', status: 'running', finished_at: nil)
    expect(run.details).to include('daily' => 1, 'chain' => 1, 'date' => '2026-12-20')
    expect(described_class.running?(account, 'daily_audit')).to be(true)
  end

  it 'reads one batch at a time until the day is read, then finishes the run' do
    run = start
    allow(reader).to receive(:more?).and_return(true, false)

    expect { described_class.perform_now(run.id, 1) }.to have_enqueued_job(described_class).with(run.id, 1)
    expect(run.reload.status).to eq('running')

    expect { described_class.perform_now(run.id, 1) }.not_to have_enqueued_job(described_class)
    # No AI call in these stubs: the run ends as skipped (with calls, as ok).
    expect(run.reload.status).to eq('skipped')
    expect(run.finished_at).to be_present
    expect(reader).to have_received(:perform).with(run: an_instance_of(CrmAiBackgroundRun), batch: described_class::BATCH).twice
    expect(Crm::Ai::DailyRound).to have_received(:new).with(account, date: Date.new(2026, 12, 20), now: kind_of(Time)).twice
  end

  it 'stops an older chain that wakes up late, so nothing is read twice' do
    run = start
    run.update!(details: run.details.merge('chain' => 2))

    described_class.perform_now(run.id, 1)

    expect(reader).not_to have_received(:perform)
    expect(run.reload.status).to eq('running')
  end

  it 'waits for a reading of the account that started first' do
    first = described_class.start!(account, 'self_learning')
    first.update_columns(started_at: 1.minute.ago) # rubocop:disable Rails/SkipsModelValidations
    run = start

    expect { described_class.perform_now(run.id, 1) }.to have_enqueued_job(described_class).with(run.id, 1)
    expect(reader).not_to have_received(:perform)
  end

  it 'ends the run when the AI agents module was turned off' do
    run = start
    account.disable_features!('ai_agents')

    described_class.perform_now(run.id, 1)

    expect(reader).not_to have_received(:perform)
    expect(run.reload).to have_attributes(skip_reason: 'disabled')
    expect(run.finished_at).to be_present
  end

  it 'queues again the readings a deploy cut short, with a new chain' do
    stalled = start
    stalled.update_columns(updated_at: 1.hour.ago) # rubocop:disable Rails/SkipsModelValidations
    moving = described_class.start!(account, 'self_learning')
    old = start
    old.update_columns(started_at: 3.days.ago, updated_at: 3.days.ago) # rubocop:disable Rails/SkipsModelValidations
    clear_enqueued_jobs

    described_class.resume_stalled

    expect(described_class).to have_been_enqueued.with(stalled.id, 2).exactly(:once)
    expect(enqueued_jobs.size).to eq(1)
    expect([stalled.reload.details['chain'], moving.reload.details['chain'], old.reload.details['chain']]).to eq([2, 1, 1])
  end

  it 'ends the run as an error when a batch fails' do
    run = start
    allow(reader).to receive(:perform).and_raise(StandardError, 'boom')

    expect { described_class.perform_now(run.id, 1) }.to raise_error(StandardError, 'boom')
    expect(run.reload.status).to eq('error')
  end
end
