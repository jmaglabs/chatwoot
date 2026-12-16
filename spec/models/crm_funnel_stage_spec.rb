require 'rails_helper'

RSpec.describe CrmFunnelStage do
  let(:funnel) { create(:crm_funnel) }

  it 'requires a name and a hex color' do
    stage = build(:crm_funnel_stage, funnel: funnel, name: '', color: 'red')

    expect(stage).not_to be_valid
    expect(stage.errors[:name]).to include(I18n.t('crm_funnels.errors.stage_name_blank'))
    expect(stage.errors[:color]).to include(I18n.t('crm_funnels.errors.stage_color_invalid'))
  end

  it 'fills account, default color and the next position' do
    first = create(:crm_funnel_stage, funnel: funnel, account: nil, color: nil)
    second = create(:crm_funnel_stage, funnel: funnel)

    expect(first.account).to eq(funnel.account)
    expect(first.color).to eq(described_class::DEFAULT_COLOR)
    expect([first.position, second.position]).to eq([0, 1])
  end

  it 'allows at most one won and one lost stage per funnel' do
    create(:crm_funnel_stage, :won, funnel: funnel)
    create(:crm_funnel_stage, :lost, funnel: funnel)

    second_won = build(:crm_funnel_stage, :won, funnel: funnel)
    second_lost = build(:crm_funnel_stage, :lost, funnel: funnel)

    expect(second_won).not_to be_valid
    expect(second_won.errors[:kind]).to include(I18n.t('crm_funnels.errors.won_stage_taken'))
    expect(second_lost).not_to be_valid
    expect(second_lost.errors[:kind]).to include(I18n.t('crm_funnels.errors.lost_stage_taken'))
    expect(build(:crm_funnel_stage, :won)).to be_valid
    expect(build(:crm_funnel_stage, funnel: funnel)).to be_valid
  end

  it 'lets a won stage be saved again' do
    won = create(:crm_funnel_stage, :won, funnel: funnel)

    expect(won.update(name: 'Fechado')).to be(true)
  end

  it 'cannot be destroyed while it has cards' do
    stage = create(:crm_funnel_stage, funnel: funnel)
    create(:crm_task, funnel: funnel, stage: stage)

    expect { stage.destroy }.to raise_error(ActiveRecord::DeleteRestrictionError)
  end
end
