require 'rails_helper'

RSpec.describe Crm::AiAgents::RouterDestination do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:funnel) { create(:crm_funnel, :with_stages, account: account, name: 'Vendas') }
  let(:stages) { funnel.stages.to_a }

  def take_to(stage)
    described_class.new(conversation, stage).apply
  end

  def card(of = funnel)
    CrmTask.find_by(conversation: conversation, funnel: of)
  end

  it 'creates the card when the conversation has none in that funnel' do
    expect(take_to(stages[1])).to eq('created')
    expect(card).to have_attributes(stage: stages[1], account_id: account.id)
  end

  it 'moves a card forward in the same funnel' do
    create(:crm_task, funnel: funnel, stage: stages[0], conversation: conversation)

    expect(take_to(stages[1])).to eq('moved')
    expect(card.reload.stage).to eq(stages[1])
  end

  it 'leaves a card that is already there or further on' do
    create(:crm_task, funnel: funnel, stage: stages[1], conversation: conversation)

    expect(take_to(stages[1])).to eq('already')
    expect(take_to(stages[0])).to eq('ahead')
    expect(card.reload.stage).to eq(stages[1])
  end

  it 'leaves a won or lost card closed' do
    create(:crm_task, funnel: funnel, stage: stages[3], conversation: conversation)

    expect(take_to(stages[1])).to eq('closed')
    expect(card.reload.stage).to eq(stages[3])
  end

  it 'leaves the cards of other funnels as they are' do
    other = create(:crm_funnel, :with_stages, account: account)
    create(:crm_task, funnel: other, stage: other.stages.second, conversation: conversation)

    expect(take_to(stages[0])).to eq('created')
    expect(card(other).stage).to eq(other.stages.second)
  end

  it 'names the stage with its funnel' do
    expect(described_class.new(conversation, stages[1]).label).to eq('Vendas › Em andamento')
  end
end
