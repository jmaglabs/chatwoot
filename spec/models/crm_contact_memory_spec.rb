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

  it 'limits the notes of the AI and of the team apart', :aggregate_failures do
    stub_const("#{described_class}::MAX_AI_PER_CONTACT", 1)
    create(:crm_contact_memory, :of_ai, account: account, contact: contact)

    expect(build(:crm_contact_memory, :of_ai, account: account, contact: contact)).not_to be_valid
    expect(build(:crm_contact_memory, account: account, contact: contact)).to be_valid
    expect(build(:crm_contact_memory, :of_ai, account: account, kind: 'outro')).not_to be_valid
  end

  it 'gives a note of the AI to the person who changes it, and keeps the author of the ones of the team', :aggregate_failures do
    user = create(:user, account: account)
    memory = create(:crm_contact_memory, :of_ai, account: account, contact: contact)
    memory.taken_over_by(user).update!(content: 'Corrigida.')
    expect(memory.reload).to have_attributes(source: 'manual', created_by: user, written_by_ai?: false)

    memory.taken_over_by(create(:user, account: account)).save!
    expect(memory.reload.created_by).to eq(user)
  end

  it 'joins the notes of two contacts, each group up to its limit', :aggregate_failures do
    stub_const("#{described_class}::MAX_AI_PER_CONTACT", 1)
    other = create(:contact, account: account)
    create(:crm_contact_memory, :of_ai, account: account, contact: contact, content: 'Da IA.')
    create(:crm_contact_memory, :of_ai, account: account, contact: other, content: 'Não cabe.')
    create(:crm_contact_memory, account: account, contact: other, content: 'Da equipe.')

    described_class.merge!(base: contact, mergee: other)
    expect(described_class.where(contact: contact).pluck(:content)).to contain_exactly('Da IA.', 'Da equipe.')
  end

  it 'goes away with the contact' do
    create(:crm_contact_memory, account: account, contact: contact)

    contact.destroy!
    expect(described_class.count).to eq(0)
  end
end
