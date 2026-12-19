require 'rails_helper'

RSpec.describe Crm::Ai::Context do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }

  def context(query = nil, agent: nil)
    described_class.new(conversation: conversation, query: query, agent: agent)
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

  it 'starts with the company memory, whatever the agent may read of the base' do
    create(:crm_company_memory, account: account, content: 'Rua das Flores, 10.')
    create(:crm_company_memory, account: account, content: 'Promoção de Natal.', valid_until: 1.week.ago.to_date)
    create(:crm_company_memory, content: 'Outra empresa.')
    create(:crm_knowledge_item, account: account, title: 'Entrega', content: 'Até 5 dias úteis.')
    agent = create(:crm_ai_agent, account: account, knowledge_scope: 'selected',
                                  knowledge_item_ids: [create(:crm_knowledge_item, account: account, title: 'Trocas', content: '30 dias.').id])

    company, knowledge = context(agent: agent).sections

    expect(company).to start_with('## Company memory').and end_with("\n- Rua das Flores, 10.")
    expect(knowledge).to include('Trocas')
    expect(knowledge).not_to include('Entrega')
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

  describe 'with an agent' do
    let(:agent) { create(:crm_ai_agent, account: account) }
    let!(:shared) { create(:crm_knowledge_item, account: account, title: 'Entrega') }
    let!(:own) { create(:crm_knowledge_item, account: account, title: 'Só da Luna', crm_ai_agent: agent) }
    let!(:file) { create(:crm_knowledge_file, account: account, name: 'manual.txt', text: 'Como trocar') }

    def titles(agent)
      context('entrega', agent: agent).then { |read| [read.knowledge_items.map(&:title).sort, read.files_count] }
    end

    it 'reads the whole base and the articles that are only of this agent' do
      expect(titles(agent)).to eq([['Entrega', 'Só da Luna'], 1])
      expect(titles(create(:crm_ai_agent, account: account))).to eq([['Entrega'], 1])
      expect(titles(nil)).to eq([['Entrega'], 1])
    end

    it 'reads only what was chosen, while it is on and ready' do
      agent.update!(knowledge_scope: 'selected', knowledge_item_ids: [own.id])
      expect(titles(agent)).to eq([['Só da Luna'], 0])

      agent.update!(knowledge_item_ids: [shared.id], knowledge_file_ids: [file.id])
      expect(titles(agent)).to eq([['Entrega'], 1])

      shared.update!(active: false)
      file.update!(status: 'reading')
      expect(context('entrega', agent: agent).sections).to eq([])
    end
  end

  describe 'files' do
    let(:long_text) { Array.new(400) { |n| "Parágrafo #{n} sobre a entrega da loja.\n\n" }.join }

    it 'adds the files in their own section and leaves the one of the articles as it was' do
      create(:crm_knowledge_item, account: account, title: 'Entrega', content: 'Até 5 dias úteis.')
      before = context('entrega').sections
      create(:crm_knowledge_file, account: account, name: 'manual.txt', text: long_text)

      articles, files = context('entrega').sections

      expect(articles).to eq(before.first)
      expect(files).to include('<file name="manual.txt">', 'sobre a entrega')
      expect(context('entrega').files_count).to eq(1)
    end

    it 'never lets big files push the articles out nor pass their own limit' do
      25.times { |n| create(:crm_knowledge_item, account: account, title: "Artigo #{n}", content: 'entrega ' * 100) }
      before = context('entrega').knowledge_items.map(&:id)
      3.times { create(:crm_knowledge_file, account: account, text: long_text) }

      with_files = context('entrega')

      expect(with_files.knowledge_items.map(&:id)).to eq(before)
      expect(with_files.sections.second.length)
        .to be <= Crm::Knowledge::Excerpts::MAX_CHARS + Crm::Knowledge::Excerpts::INTRO.length
    end
  end
end
