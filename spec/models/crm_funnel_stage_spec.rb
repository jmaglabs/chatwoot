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

  describe 'meaning and description for the AI' do
    it 'starts without a meaning and turns blank values into nil' do
      stage = create(:crm_funnel_stage, funnel: funnel, meaning: '', ai_description: '  ')

      expect(stage.reload).to have_attributes(meaning: nil, ai_description: nil)
    end

    it 'accepts only the fixed meanings' do
      described_class::MEANINGS.each do |meaning|
        expect(build(:crm_funnel_stage, funnel: funnel, meaning: meaning)).to be_valid
      end

      stage = build(:crm_funnel_stage, funnel: funnel, meaning: 'won')
      expect(stage).not_to be_valid
      expect(stage.errors[:meaning]).to include(I18n.t('crm_funnels.errors.stage_meaning_invalid'))
    end

    it 'limits the description for the AI to 500 characters' do
      expect(build(:crm_funnel_stage, funnel: funnel, ai_description: 'a' * 500)).to be_valid

      stage = build(:crm_funnel_stage, funnel: funnel, ai_description: 'a' * 501)
      expect(stage).not_to be_valid
      expect(stage.errors[:ai_description]).to include(I18n.t('crm_funnels.errors.stage_ai_description_too_long'))
    end

    it 'sends both in the event data' do
      stage = create(:crm_funnel_stage, funnel: funnel, meaning: 'proposal', ai_description: 'Proposta enviada ao cliente')

      expect(stage.push_event_data).to include(meaning: 'proposal', ai_description: 'Proposta enviada ao cliente')
    end
  end

  describe 'event routes' do
    let(:funnel) { create(:crm_funnel, :with_stages) }
    let(:stage) { funnel.stages.second }

    it 'removes the routes to a deleted stage and keeps the others' do
      funnel.update!(event_routes: { 'customer_replied' => stage.id, 'case_opened' => funnel.stages.first.id })

      stage.destroy!

      expect(funnel.reload.event_routes).to eq('case_opened' => funnel.stages.first.id)
    end

    it 'leaves the funnel alone when the stage had no route' do
      funnel.update!(event_routes: { 'case_opened' => funnel.stages.first.id })

      expect { stage.destroy! }.not_to(change { funnel.reload.updated_at })
    end
  end
end
