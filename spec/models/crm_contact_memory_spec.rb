require 'rails_helper'

RSpec.describe CrmContactMemory do
  let(:account) { create(:account) }
  let(:contact) { create(:contact, account: account) }

  it 'strips the note and validates its size' do
    memory = create(:crm_contact_memory, account: account, contact: contact, content: '  Tem dois filhos. ')
    expect(memory.content).to eq('Tem dois filhos.')

    long = build(:crm_contact_memory, account: account, contact: contact, content: 'a' * (described_class::MAX_CONTENT + 1))
    expect(long).not_to be_valid
    expect(long.errors[:content]).to eq([I18n.t('crm_contact_memories.errors.content_long')])
    expect(build(:crm_contact_memory, account: account, contact: contact, content: ' ')).not_to be_valid
  end

  it 'refuses a contact of another account' do
    memory = build(:crm_contact_memory, account: account, contact: create(:contact))

    expect(memory).not_to be_valid
    expect(memory.errors[:contact_id]).to eq([I18n.t('crm_contact_memories.errors.contact_invalid')])
  end

  it 'limits the notes per contact' do
    stub_const("#{described_class}::MAX_PER_CONTACT", 1)
    create(:crm_contact_memory, account: account, contact: contact)

    expect(build(:crm_contact_memory, account: account, contact: contact)).not_to be_valid
    expect(build(:crm_contact_memory, account: account)).to be_valid
  end

  it 'goes away with the contact' do
    create(:crm_contact_memory, account: account, contact: contact)

    contact.destroy!
    expect(described_class.count).to eq(0)
  end
end
