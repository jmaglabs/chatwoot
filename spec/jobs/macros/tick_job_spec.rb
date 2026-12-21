require 'rails_helper'

RSpec.describe Macros::TickJob do
  let(:account) { create(:account) }

  it 'wakes only the runs whose time is over and the ones cut by a restart' do
    due = create(:macro_run, account: account, wake_at: 1.minute.ago)
    cut = create(:macro_run, account: account, status: :running, wake_at: nil, updated_at: 11.minutes.ago)
    create(:macro_run, account: account, wake_at: 1.hour.from_now)
    create(:macro_run, account: account, status: :running, wake_at: nil)
    create(:macro_run, account: account, status: :cancelled, wake_at: 1.hour.ago)

    described_class.perform_now

    ids = enqueued_jobs.select { |job| job['job_class'] == 'Macros::AdvanceRunJob' }.map { |job| job['arguments'].first }
    expect(ids).to contain_exactly(due.id, cut.id)
  end

  it 'runs every minute' do
    schedule = YAML.load_file(Rails.root.join('config/schedule.yml'))
    expect(schedule['macros_tick_job']).to include('cron' => '* * * * *', 'class' => described_class.name)
  end

  it 'reports an error of a run and does not raise it' do
    run = create(:macro_run, account: account, wake_at: 1.minute.ago)
    tracker = instance_double(ChatwootExceptionTracker, capture_exception: true)
    allow(Macros::Runner).to receive(:new).and_raise(StandardError)
    allow(ChatwootExceptionTracker).to receive(:new).and_return(tracker)

    expect { Macros::AdvanceRunJob.perform_now(run.id) }.not_to raise_error
    expect(tracker).to have_received(:capture_exception)
  end
end
