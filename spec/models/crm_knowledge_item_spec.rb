require 'rails_helper'

RSpec.describe CrmKnowledgeItem do
  let(:account) { create(:account) }

  it 'strips the text and starts active and manual' do
    item = create(:crm_knowledge_item, account: account, title: '  Entrega  ', content: "  Até 5 dias.\n ")

    expect(item).to have_attributes(title: 'Entrega', content: 'Até 5 dias.', active: true, source: 'manual')
  end

  it 'gives readable errors for blank and long text and an unknown source' do
    item = described_class.new(account: account, title: '', content: 'a' * (described_class::MAX_CONTENT + 1), source: 'x')

    expect(item).not_to be_valid
    expect(item.errors[:title]).to eq([I18n.t('crm_knowledge.errors.title_blank')])
    expect(item.errors[:content]).to eq([I18n.t('crm_knowledge.errors.content_long')])
    expect(item.errors[:source]).to be_present
    expect(described_class.new(account: account, title: 'a' * 151, content: 'x')).not_to be_valid
  end

  it 'limits the articles per account' do
    stub_const("#{described_class}::MAX_PER_ACCOUNT", 2)
    create_list(:crm_knowledge_item, 2, account: account)

    item = build(:crm_knowledge_item, account: account)
    expect(item).not_to be_valid
    expect(item.errors[:base]).to eq([I18n.t('crm_knowledge.errors.too_many', max: 2)])
    expect(build(:crm_knowledge_item)).to be_valid
  end

  it 'counts each file as one item of the same limit' do
    stub_const("#{described_class}::MAX_PER_ACCOUNT", 2)
    create(:crm_knowledge_item, account: account)
    create(:crm_knowledge_file, account: account, text: 'Frase comprida. ' * 500)

    expect(build(:crm_knowledge_item, account: account)).not_to be_valid
    expect(build(:crm_knowledge_file, account: account)).not_to be_valid
    expect(build(:crm_knowledge_file)).to be_valid
  end
end
