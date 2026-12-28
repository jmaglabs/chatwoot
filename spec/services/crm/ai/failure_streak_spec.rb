require 'rails_helper'

RSpec.describe Crm::Ai::FailureStreak do
  let(:run) { create(:crm_ai_background_run, status: 'running', details: { 'daily' => 1 }) }
  let(:first) { Time.utc(2026, 12, 27, 5, 47) }

  it 'stops at the tenth conversation in a row without an answer, also across batches' do
    results = Array.new(10) do |index|
      described_class.new(run).add('timeout', at: first + index.minutes).tap do
        run.save!
        run.reload
      end
    end

    expect(results).to eq([*Array.new(9, false), true])
    expect(described_class.new(run).since).to eq(first)
  end

  it 'starts again after an answer' do
    streak = described_class.new(run)
    9.times { streak.add('timeout', at: first) }
    expect(streak).to be_any

    expect(streak.add(nil)).to be(false)
    expect(streak).not_to be_any
    expect(streak.add('timeout', at: first + 1.hour)).to be(false)
    expect(streak.since).to eq(first + 1.hour)
  end

  it 'does not count what is about the text of one conversation' do
    streak = described_class.new(run)

    expect(Array.new(12) { streak.add('content_filtered', at: first) }).to all(be(false))
    expect(streak).not_to be_any
  end

  it 'works without a run' do
    streak = described_class.new(nil)

    expect(Array.new(10) { streak.add('timeout') }.last).to be(true)
    expect(streak.since).to be_nil
  end
end
