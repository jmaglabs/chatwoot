require 'rails_helper'

RSpec.describe Crm::Ai::SetupApply do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:service) { described_class.new(account, user: admin) }
  let(:agent) { { name: 'Atendimento', instructions: 'Você atende a padaria.', handoff_message: 'Vou chamar alguém.' } }

  include_context 'with CRM AI account key encryption'

  before { create(:crm_ai_provider_key, account: account, provider: 'anthropic') }

  def apply(facts: ['Abre das 7h às 19h.'], articles: [{ title: 'Preços', content: 'Pão: R$ 1,00' }], agent: self.agent,
            provider: 'anthropic')
    service.perform(facts: facts, articles: articles, agent: agent, provider: provider)
  end

  it 'saves the facts, the articles and the agent turned off, with the cheapest model' do
    created = apply

    expect(created).to include(facts_count: 1, articles_count: 1)
    expect(CrmCompanyMemory.where(account: account).pluck(:content, :source, :created_by_id)).to eq([['Abre das 7h às 19h.', 'manual', admin.id]])
    expect(CrmKnowledgeItem.where(account: account).pluck(:title, :active)).to eq([['Preços', true]])
    expect(created[:agent]).to have_attributes(name: 'Atendimento', enabled: false, provider: 'anthropic', model: 'claude-haiku-4-5',
                                               instructions: 'Você atende a padaria.', handoff_message: 'Vou chamar alguém.')
    expect(created[:agent].inboxes).to be_empty
    expect(created[:agent].versions.pluck(:source)).to eq(['created'])
  end

  it 'saves nothing when one part is invalid' do
    expect { apply(articles: [{ title: 'Preços', content: '' }]) }.to raise_error(ActiveRecord::RecordInvalid)

    expect([CrmCompanyMemory.count, CrmKnowledgeItem.count, CrmAiAgent.count]).to eq([0, 0, 0])
  end

  it 'refuses a provider without a key' do
    expect { apply(provider: 'openai') }.to raise_error(ActiveRecord::RecordInvalid)
    expect(CrmAiAgent.count).to eq(0)
  end

  it 'refuses more than the assistant proposes' do
    facts = Array.new(Crm::Ai::SetupAssistant::MAX_FACTS + 1) { |index| "Fato #{index}" }

    expect { apply(facts: facts) }.to raise_error(described_class::Invalid)
    expect { apply(agent: {}) }.to raise_error(described_class::Invalid)
  end
end
