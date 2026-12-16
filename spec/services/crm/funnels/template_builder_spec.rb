require 'rails_helper'

RSpec.describe Crm::Funnels::TemplateBuilder do
  def build_funnel(account, template)
    described_class.new(account: account, name: "Funil #{template}", template: template).perform
  end

  def stage_summary(funnel)
    funnel.stages.reload.map { |stage| [stage.name, stage.kind] }
  end

  context 'when the account speaks Portuguese' do
    let(:account) { create(:account, locale: 'pt_BR') }

    it 'creates the blank template' do
      expect(stage_summary(build_funnel(account, 'blank'))).to eq(
        [['A fazer', 'open'], ['Em andamento', 'open'], %w[Concluído won]]
      )
    end

    it 'creates the sales template' do
      expect(stage_summary(build_funnel(account, 'sales'))).to eq(
        [['Novo lead', 'open'], %w[Qualificando open], ['Proposta enviada', 'open'], %w[Negociação open],
         ['Oportunidade ganha', 'won'], ['Oportunidade perdida', 'lost']]
      )
    end

    it 'creates the support template' do
      expect(stage_summary(build_funnel(account, 'support'))).to eq(
        [%w[Novo open], ['Em análise', 'open'], ['Aguardando cliente', 'open'], %w[Resolvido won], %w[Cancelado lost]]
      )
    end

    it 'creates the recruitment template' do
      expect(stage_summary(build_funnel(account, 'recruitment'))).to eq(
        [%w[Candidatura open], %w[Triagem open], %w[Entrevista open], %w[Proposta open], %w[Contratado won], %w[Reprovado lost]]
      )
    end

    it 'treats plain pt like pt_BR' do
      account.update!(locale: 'pt')

      expect(build_funnel(account, 'blank').stages.first.name).to eq('A fazer')
    end
  end

  context 'when the account speaks another language' do
    let(:account) { create(:account, locale: 'en') }

    it 'uses English stage names' do
      expect(stage_summary(build_funnel(account, 'sales'))).to eq(
        [['New lead', 'open'], %w[Qualifying open], ['Proposal sent', 'open'], %w[Negotiation open], ['Deal won', 'won'],
         ['Deal lost', 'lost']]
      )
      expect(stage_summary(build_funnel(account, 'support')).map(&:first))
        .to eq(['New', 'Under review', 'Waiting on customer', 'Resolved', 'Canceled'])
      expect(stage_summary(build_funnel(account, 'recruitment')).map(&:first)).to eq(%w[Application Screening Interview Offer Hired Rejected])
    end
  end

  it 'defaults to the blank template, with ordered positions and no red or amber colors' do
    account = create(:account)
    funnel = described_class.new(account: account, name: 'Sem modelo').perform

    expect(funnel.template).to eq('blank')
    expect(funnel.stages.map(&:position)).to eq([0, 1, 2])
    expect(funnel.stages.map(&:color)).to all(be_in(CrmFunnelStage::PALETTE))
  end

  it 'creates nothing when the funnel is invalid' do
    account = create(:account)
    create(:crm_funnel, account: account, name: 'Vendas')

    expect { described_class.new(account: account, name: 'vendas', template: 'sales').perform }
      .to raise_error(ActiveRecord::RecordInvalid)
    expect(CrmFunnelStage.count).to eq(0)
  end
end
