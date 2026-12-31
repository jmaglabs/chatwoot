require 'rails_helper'

RSpec.describe InstagramCommentAgent do
  let(:account) { create(:account) }

  it 'is born off, keeping complaints and prices for the team' do
    agent = described_class.for(account)

    expect(agent).to have_attributes(enabled: false, team_topics: %w[complaint price], knowledge_scope: 'all')
    expect(agent).to be_new_record
  end

  it 'refuses instructions that are too long' do
    agent = described_class.for(account)
    agent.instructions = 'a' * (described_class::MAX_INSTRUCTIONS + 1)

    expect(agent).not_to be_valid
  end

  it 'loses a deleted article or file, and never starts reading the whole base because of it' do
    item = create(:crm_knowledge_item, account: account)
    agent = described_class.create!(account: account, knowledge_scope: 'selected', knowledge_item_ids: [item.id])

    item.destroy!

    expect(agent.reload).to have_attributes(knowledge_scope: 'selected', knowledge_item_ids: [])
    expect(agent).not_to be_whole_base
  end

  it 'takes the new version of a chosen article' do
    old = create(:crm_knowledge_item, account: account)
    agent = described_class.create!(account: account, knowledge_scope: 'selected', knowledge_item_ids: [old.id])

    described_class.replace_knowledge_item(account.id, old.id, old.id + 1)

    expect(agent.reload.knowledge_item_ids).to eq([old.id + 1])
  end
end
