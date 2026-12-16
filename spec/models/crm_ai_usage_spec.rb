require 'rails_helper'

RSpec.describe CrmAiUsage do
  it 'accepts the known statuses only' do
    described_class::STATUSES.each do |status|
      expect(build(:crm_ai_usage, status: status)).to be_valid
    end
    expect(build(:crm_ai_usage, status: 'sent')).not_to be_valid
  end

  it 'validates feature, tokens and cost' do
    expect(build(:crm_ai_usage, feature: 'Agent X')).not_to be_valid
    expect(build(:crm_ai_usage, input_tokens: -1)).not_to be_valid
    expect(build(:crm_ai_usage, cost_cents: -0.1)).not_to be_valid
    expect(build(:crm_ai_usage, feature: 'new_feature_2')).to be_valid
  end

  it 'keeps six decimals of cost' do
    usage = create(:crm_ai_usage, cost_cents: '0.162345')

    expect(usage.reload.cost_cents).to eq(BigDecimal('0.162345'))
  end

  it 'lists the latest first and filters by period' do
    account = create(:account)
    old = create(:crm_ai_usage, account: account, created_at: 2.months.ago)
    recent = create(:crm_ai_usage, account: account)

    expect(described_class.recent_first).to eq([recent, old])
    expect(described_class.created_between(1.day.ago..Time.current)).to eq([recent])
  end

  it 'keeps the usage when the conversation is deleted and goes away with the account' do
    account = create(:account)
    conversation = create(:conversation, account: account)
    usage = create(:crm_ai_usage, account: account, conversation: conversation)

    conversation.destroy!
    expect(usage.reload.conversation_id).to eq(conversation.id)

    expect { account.destroy! }.to change(described_class, :count).by(-1)
  end
end
