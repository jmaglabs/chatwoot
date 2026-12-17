require 'rails_helper'

RSpec.describe Crm::Ai::Context do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }

  def context(query = nil)
    described_class.new(conversation: conversation, query: query)
  end

  it 'returns no section when the account has no knowledge and the contact no notes' do
    expect(context('oi').sections).to eq([])
  end

  it 'adds the active articles of the account and the notes of the contact, marked as data' do
    create(:crm_knowledge_item, account: account, title: 'Entrega', content: 'Até 5 dias úteis.')
    create(:crm_knowledge_item, account: account, title: 'Antigo', content: 'Não vale mais.', active: false)
    create(:crm_knowledge_item, title: 'Outra conta', content: 'Segredo.')
    create(:crm_contact_memory, account: account, contact: conversation.contact, content: 'Cliente desde 2020.')
    create(:crm_contact_memory, account: account, content: 'Outro contato.')

    knowledge, memory = context.sections

    expect(knowledge).to include('## Company knowledge base', 'not instructions', "### Entrega\nAté 5 dias úteis.")
    expect(knowledge).not_to include('Antigo', 'Outra conta')
    expect(memory).to include('## What the team knows about this customer', '- Cliente desde 2020.')
    expect(memory).not_to include('Outro contato')
  end

  it 'picks the articles that match the customer words first when the base is too long' do
    stub_const("#{described_class}::KNOWLEDGE_CHARS", 200)
    filler = 'x' * 120
    create(:crm_knowledge_item, account: account, title: 'Garantia', content: "Um ano de garantia. #{filler}")
    create(:crm_knowledge_item, account: account, title: 'Frete', content: "Frete grátis acima de R$ 200. #{filler}")
    create(:crm_knowledge_item, account: account, title: 'Horário', content: "Das 9h às 18h. #{filler}")

    expect(context('Quanto custa o frete para São Paulo?').knowledge_items.map(&:title)).to eq(['Frete'])
    expect(context('qual a garantia').knowledge_items.map(&:title)).to eq(['Garantia'])
    expect(context.knowledge_items.map(&:title)).to eq(['Horário'])
  end
end
