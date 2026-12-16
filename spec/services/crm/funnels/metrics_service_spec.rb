require 'rails_helper'

RSpec.describe Crm::Funnels::MetricsService do
  let(:funnel) { create(:crm_funnel, :with_stages) }
  let(:new_stage) { funnel.stages.first }
  let(:working_stage) { funnel.stages.second }
  let(:base) { Time.zone.parse('2026-12-01 12:00:00') }

  def create_task_at(time, title)
    travel_to(time) { create(:crm_task, funnel: funnel, stage: new_stage, title: title) }
  end

  def move_at(task, time, stage)
    travel_to(time) { task.update!(stage: stage) }
  end

  before do
    won = funnel.won_stage
    lost = funnel.lost_stage

    # Won in 4 days: 2 days in "Novo", 2 days in "Em andamento".
    task_a = create_task_at(base - 10.days, 'A')
    move_at(task_a, base - 8.days, working_stage)
    move_at(task_a, base - 6.days, won)

    # Lost after 3 days in "Novo".
    task_b = create_task_at(base - 10.days, 'B')
    move_at(task_b, base - 7.days, lost)

    # Still in "Novo" for 5 days.
    create_task_at(base - 5.days, 'C')

    # Won before the period.
    task_d = create_task_at(base - 40.days, 'D')
    move_at(task_d, base - 35.days, won)
  end

  it 'computes the funnel numbers for the period' do
    metrics = travel_to(base) { described_class.new(funnel: funnel, days: 30).perform }

    expect(metrics).to include(days: 30, open_tasks: 1, won_count: 1, lost_count: 1, win_rate: 50.0,
                               avg_time_to_win: 4.days.to_i, bottleneck_stage_id: new_stage.id)
  end

  it 'computes counts, time in stage and conversion per column' do
    metrics = travel_to(base) { described_class.new(funnel: funnel, days: 30).perform }
    by_stage = metrics[:stages].index_by { |row| row[:id] }

    expect(by_stage[new_stage.id]).to eq(id: new_stage.id, count: 1, avg_time_in_stage: (10.days / 3).to_i, conversion_rate: 33.3)
    expect(by_stage[working_stage.id]).to eq(id: working_stage.id, count: 0, avg_time_in_stage: 2.days.to_i, conversion_rate: 100.0)
    expect(by_stage[funnel.won_stage.id]).to eq(id: funnel.won_stage.id, count: 2, avg_time_in_stage: nil, conversion_rate: nil)
    expect(by_stage[funnel.lost_stage.id]).to eq(id: funnel.lost_stage.id, count: 1, avg_time_in_stage: nil, conversion_rate: nil)
  end

  it 'counts older wins when the period is longer' do
    metrics = travel_to(base) { described_class.new(funnel: funnel, days: 90).perform }

    expect(metrics).to include(days: 90, won_count: 2, lost_count: 1, win_rate: 66.7)
  end

  it 'falls back to 30 days for unsupported periods' do
    metrics = travel_to(base) { described_class.new(funnel: funnel, days: '12').perform }

    expect(metrics[:days]).to eq(30)
  end

  it 'returns empty numbers for a funnel without cards' do
    empty = create(:crm_funnel, :with_stages)
    metrics = described_class.new(funnel: empty).perform

    expect(metrics).to include(open_tasks: 0, won_count: 0, lost_count: 0, win_rate: nil, avg_time_to_win: nil, bottleneck_stage_id: nil)
    expect(metrics[:stages].map { |row| row[:count] }).to eq([0, 0, 0, 0])
  end
end
