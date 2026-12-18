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

  it 'does not accept a WhatsApp Flow deleted in Chatwoot' do
    flow = create(:whatsapp_flow)
    rule = build(:crm_lead_rule, account: flow.account, condition_type: 'whatsapp_flow', whatsapp_flow: flow)
    expect(rule).to be_valid

    flow.update!(removed_at: Time.current)

    expect(rule).not_to be_valid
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

  describe 'lead source condition' do
    let(:source) { create(:crm_lead_source, account: account) }

    it 'needs a source of the account or any source' do
      expect(build(:crm_lead_rule, account: account, condition_type: 'lead_source')).not_to be_valid
      expect(build(:crm_lead_rule, account: account, condition_type: 'lead_source', lead_source: create(:crm_lead_source))).not_to be_valid
      expect(build(:crm_lead_rule, account: account, condition_type: 'lead_source', lead_source: source)).to be_valid

      any = create(:crm_lead_rule, account: account, condition_type: 'lead_source', any_lead_source: true, lead_source: source)
      expect(any).to have_attributes(lead_source_id: nil, incomplete?: false)
    end

    it 'drops any source when the condition changes' do
      rule = create(:crm_lead_rule, account: account, condition_type: 'lead_source', any_lead_source: true)

      rule.update!(condition_type: 'whatsapp_ad')

      expect(rule.any_lead_source).to be(false)
    end
  end

  describe 'actions' do
    let(:funnel) { create(:crm_funnel, :with_stages, account: account) }

    it 'opens conversations only in inboxes of the account that allow it' do
      api_inbox = create(:channel_api, account: account).inbox

      expect(build(:crm_lead_rule, account: account, target_inbox: api_inbox)).to be_valid
      expect(build(:crm_lead_rule, account: account, target_inbox: create(:channel_api).inbox)).not_to be_valid
      invalid = build(:crm_lead_rule, account: account, target_inbox: create(:channel_telegram, account: account).inbox)
      expect(invalid).not_to be_valid
      expect(invalid.errors[:target_inbox_id]).to be_present
    end

    it 'accepts as assignee only people who can own cards of the funnel, and drops it without funnel' do
      member = create(:user, account: account, role: :agent)
      outsider = create(:user, account: account, role: :agent)
      create(:crm_funnel_member, funnel: funnel, user: member)

      expect(build(:crm_lead_rule, account: account, funnel: funnel, assignee: member)).to be_valid
      expect(build(:crm_lead_rule, account: account, funnel: funnel, assignee: outsider)).not_to be_valid
      expect(build(:crm_lead_rule, account: account, funnel: funnel, assignee: create(:user))).not_to be_valid
      expect(create(:crm_lead_rule, account: account, assignee: member).assignee_id).to be_nil
    end
  end
end
