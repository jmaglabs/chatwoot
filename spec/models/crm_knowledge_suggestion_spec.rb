require 'rails_helper'

RSpec.describe CrmKnowledgeSuggestion do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:suggestion) { create(:crm_knowledge_suggestion, account: account, title: 'Trocas', content: 'Até 30 dias.') }

  it 'becomes a knowledge item, with the edited text, only when approved' do
    item = suggestion.approve!(user: admin, content: 'Até 30 dias, com nota fiscal.')

    expect(item).to have_attributes(title: 'Trocas', content: 'Até 30 dias, com nota fiscal.', source: 'ai_suggestion',
                                    created_by: admin, active: true)
    expect(suggestion.reload).to have_attributes(status: 'approved', knowledge_item: item, reviewed_by: admin)
  end

  it 'keeps a rejected suggestion out of the knowledge base' do
    suggestion.reject!(user: admin)

    expect(suggestion.reload).to have_attributes(status: 'rejected', reviewed_by: admin)
    expect(CrmKnowledgeItem.count).to eq(0)
  end

  it 'cannot be reviewed twice' do
    suggestion.reject!(user: admin)

    expect { suggestion.approve!(user: admin) }.to raise_error(ActiveRecord::RecordInvalid)
    expect(CrmKnowledgeItem.count).to eq(0)
  end

  it 'stays pending when the approved text is invalid' do
    expect { suggestion.approve!(user: admin, title: 'x' * 151) }.to raise_error(ActiveRecord::RecordInvalid)
    expect(suggestion.reload.status).to eq('pending')
  end

  describe 'contact memory suggestions' do
    let(:contact) { create(:contact, account: account) }
    let(:memory_suggestion) { create(:crm_knowledge_suggestion, :contact_memory, account: account, contact: contact) }

    it 'becomes a note of the contact, with the edited text, only when approved' do
      memory = memory_suggestion.approve!(user: admin, content: 'Prefere ligação depois das 18h.')

      expect(memory).to have_attributes(contact: contact, content: 'Prefere ligação depois das 18h.', source: 'ai_suggestion',
                                        created_by: admin)
      expect(memory_suggestion.reload).to have_attributes(status: 'approved', contact_memory: memory)
      expect(CrmKnowledgeItem.count).to eq(0)
    end

    it 'needs a contact of the same account and the note size' do
      foreign = build(:crm_knowledge_suggestion, :contact_memory, account: account, contact: create(:contact))
      long = build(:crm_knowledge_suggestion, :contact_memory, account: account, contact: contact, content: 'x' * 501)

      expect(foreign).not_to be_valid
      expect(long).not_to be_valid
    end

    it 'is deleted with the contact' do
      memory_suggestion
      contact.destroy!

      expect(described_class.count).to eq(0)
    end
  end
end
