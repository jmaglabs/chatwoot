require 'rails_helper'

RSpec.describe CrmLeadRule do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }

  it 'needs a unique name in the account' do
    create(:crm_lead_rule, account: account, name: 'Anúncios')

    expect(build(:crm_lead_rule, account: account, name: ' anúncios ')).not_to be_valid
    expect(build(:crm_lead_rule, name: 'Anúncios')).to be_valid
    expect(build(:crm_lead_rule, account: account, name: ' ')).not_to be_valid
  end

  it 'accepts only the known conditions' do
    expect(build(:crm_lead_rule, condition_type: 'other')).not_to be_valid
  end

  it 'needs the field of its condition, from the same account' do
    expect(build(:crm_lead_rule, account: account, condition_type: 'inbox')).not_to be_valid
    expect(build(:crm_lead_rule, account: account, condition_type: 'inbox', inbox: create(:inbox))).not_to be_valid
    expect(build(:crm_lead_rule, account: account, condition_type: 'inbox', inbox: inbox)).to be_valid
    expect(build(:crm_lead_rule, account: account, condition_type: 'first_message', keyword: ' ')).not_to be_valid
    expect(build(:crm_lead_rule, account: account, condition_type: 'label', label: create(:label, account: account))).to be_valid
  end

  it 'clears what the condition does not use' do
    rule = create(:crm_lead_rule, account: account, condition_type: 'first_message', keyword: ' quero  comprar ', inbox: inbox)

    expect(rule).to have_attributes(keyword: 'quero comprar', inbox_id: nil)
    rule.update!(condition_type: 'whatsapp_ad')
    expect(rule.keyword).to be_nil
  end

  it 'needs a stage of the chosen funnel, from the same account' do
    funnel = create(:crm_funnel, :with_stages, account: account)
    other = create(:crm_funnel, :with_stages)

    expect(build(:crm_lead_rule, account: account, funnel: funnel, stage: funnel.stages.second)).to be_valid
    expect(build(:crm_lead_rule, account: account, funnel: funnel, stage: other.stages.first)).not_to be_valid
    expect(build(:crm_lead_rule, account: account, funnel: other)).not_to be_valid
  end

  it 'becomes incomplete when its target is deleted, and can still be turned off but not on' do
    label = create(:label, account: account)
    rule = create(:crm_lead_rule, account: account, condition_type: 'label', label: label)
    expect(rule).not_to be_incomplete

    label.destroy!
    rule.reload

    expect(rule).to be_incomplete
    expect(rule.update(active: false)).to be true
    expect(rule.update(active: true)).to be false
  end
end
