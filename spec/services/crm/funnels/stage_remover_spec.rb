require 'rails_helper'

RSpec.describe Crm::Funnels::StageRemover do
  let(:funnel) { create(:crm_funnel, :with_stages) }
  let(:first_stage) { funnel.stages.first }
  let(:second_stage) { funnel.stages.second }

  it 'deletes an empty stage and renumbers the others' do
    described_class.new(stage: second_stage).perform

    expect(funnel.stages.reload.map(&:position)).to eq([0, 1, 2])
    expect(funnel.stages.map(&:name)).to eq(%w[Novo Ganho Perdido])
  end

  it 'refuses to delete a stage with cards unless a target is given' do
    create(:crm_task, funnel: funnel, stage: first_stage)

    expect { described_class.new(stage: first_stage).perform }.to raise_error(described_class::Error, 'stage_has_tasks')
    expect(first_stage.reload).to be_present
  end

  it 'moves the cards to the end of the target stage with history' do
    kept = create(:crm_task, funnel: funnel, stage: second_stage, title: 'Kept').place!(second_stage, 0)
    moved = create(:crm_task, funnel: funnel, stage: first_stage, title: 'Moved').place!(first_stage, 0)

    described_class.new(stage: first_stage, move_to_stage: second_stage).perform

    expect(CrmTask.where(stage: second_stage).ordered.map(&:title)).to eq(%w[Kept Moved])
    expect(kept.reload.position).to eq(0)
    expect(moved.reload.position).to eq(1)
    expect(moved.stage_changes.last.to_stage).to eq(second_stage)
    expect { first_stage.reload }.to raise_error(ActiveRecord::RecordNotFound)
  end

  it 'closes the moved cards when the target is a won stage' do
    moved = create(:crm_task, funnel: funnel, stage: first_stage)

    described_class.new(stage: first_stage, move_to_stage: funnel.won_stage).perform

    expect(moved.reload.closed_at).to be_present
  end

  it 'rejects a target from another funnel' do
    create(:crm_task, funnel: funnel, stage: first_stage)
    other_stage = create(:crm_funnel_stage)

    expect { described_class.new(stage: first_stage, move_to_stage: other_stage).perform }
      .to raise_error(described_class::Error, 'move_target_invalid')
  end

  it 'keeps the last stage' do
    lonely = create(:crm_funnel)
    stage = create(:crm_funnel_stage, funnel: lonely)

    expect { described_class.new(stage: stage).perform }.to raise_error(described_class::Error, 'last_stage')
  end
end
