require 'rails_helper'

RSpec.describe Crm::Ai::SelfLearningEstimate do
  let(:account) { create(:account) }
  let!(:setting) { create(:crm_ai_setting, :active, account: account, self_learning_enabled: true, self_learning_confirm_cents: 100) }

  it 'uses the average of the past readings of the account' do
    create(:crm_ai_usage, account: account, feature: 'self_learning', cost_cents: 0.2)
    create(:crm_ai_usage, account: account, feature: 'self_learning', cost_cents: 0.4)
    create(:crm_ai_usage, account: account, feature: 'self_learning', cost_cents: 9, status: 'error')
    create(:crm_ai_usage, account: account, feature: 'agent', cost_cents: 9)

    payload = described_class.new(account).payload(100)

    expect(payload).to include(count: 100, basis: 'history', per_conversation_cents: 0.3, total_cents: 30.0, cap_cents: 39.0, confirm_cents: 100,
                               needs_confirmation: false, over_budget: false)
    expect(payload[:remaining_cents]).to be_within(0.01).of(10_000 - 18.6) # what the four calls spent this month
  end

  it 'uses the price of a typical call without history' do
    allow(Crm::Ai::Pricing).to receive(:cost_cents).and_return(0.25)

    expect(described_class.new(account).payload(4)).to include(basis: 'price', per_conversation_cents: 0.25, total_cents: 1.0)
  end

  it 'adds the rating when the same reading also rates the service (Avaliar on)' do
    allow(Crm::Ai::Pricing).to receive(:cost_cents).and_return(0.25)
    expect(described_class.new(account).payload(4)).to include(audits: false, per_conversation_cents: 0.25)

    CrmAiAuditSetting.for!(account).update!(enabled: true)
    expect(described_class.new(account).payload(4)).to include(audits: true, per_conversation_cents: 0.5, total_cents: 2.0)
  end

  it 'asks for a confirmation above the amount the account chose or above what is left of the monthly limit' do
    create(:crm_ai_usage, account: account, feature: 'self_learning', cost_cents: 2)

    expect(described_class.new(account).payload(51)).to include(total_cents: 102.0, needs_confirmation: true, over_budget: false)

    setting.update!(self_learning_confirm_cents: 1_000, monthly_budget_cents: 50)
    expect(described_class.new(account).payload(30)).to include(needs_confirmation: true, over_budget: true)
  end

  it 'has no remaining amount when the account has no monthly limit' do
    setting.update!(monthly_budget_cents: nil)
    create(:crm_ai_usage, account: account, feature: 'self_learning', cost_cents: 1)

    expect(described_class.new(account).payload(10)).to include(remaining_cents: nil, needs_confirmation: false, over_budget: false)
  end
end
