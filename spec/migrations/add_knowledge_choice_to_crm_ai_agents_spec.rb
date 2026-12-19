# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('db/migrate/20270106100000_add_knowledge_choice_to_crm_ai_agents')

RSpec.describe AddKnowledgeChoiceToCrmAiAgents do
  subject(:migration) { described_class.new }

  let(:account) { create(:account) }
  let(:long_text) { Array.new(200) { |n| "Parágrafo #{n}: entrega 'grátis' \\ acima de R$ 200." }.join("\n\n") }
  let(:agent) { create(:crm_ai_agent, account: account, name: 'Luna') }

  def redo_migration
    ActiveRecord::Migration.suppress_messages do
      migration.down
      migration.up
    end
    [CrmAiAgent, CrmKnowledgeItem].each(&:reset_column_information)
  end

  it 'turns the text of an agent into articles that only it reads, without losing a word' do
    agent.update_columns(knowledge: long_text, draft: { 'knowledge' => 'Texto do rascunho' }) # rubocop:disable Rails/SkipsModelValidations
    create(:crm_ai_agent, account: account)

    redo_migration

    published, draft = CrmKnowledgeItem.where(crm_ai_agent_id: agent.id).order(:id).partition(&:active)
    expect(CrmKnowledgeItem.count).to eq(published.size + 1)
    expect(published.map(&:title).first).to eq("Conhecimento de Luna (1 de #{published.size})")
    expect(published).to all(be_valid)
    expect(published.map(&:content).join("\n\n")).to eq(long_text)
    expect(draft.map(&:content)).to eq(['Texto do rascunho'])
    expect(CrmAiAgent.find(agent.id)).to have_attributes(knowledge: long_text, knowledge_scope: 'all')
  end

  it 'turns them off when it is undone' do
    item = create(:crm_knowledge_item, account: account, crm_ai_agent: agent)

    redo_migration

    expect(CrmKnowledgeItem.find(item.id)).to have_attributes(active: false, crm_ai_agent_id: nil)
  end
end
