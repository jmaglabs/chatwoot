require 'rails_helper'

RSpec.describe Crm::Ai::AuditEstimate do
  let(:account) { create(:account) }
  let(:setting) { CrmAiAuditSetting.for!(account) }
  let(:attendant) { create(:user, account: account) }

  let!(:curator) { create(:crm_ai_setting, :active, account: account, self_learning_daily_limit: 2) }

  def answered(customer: true)
    conversation = create(:conversation, account: account)
    create(:message, account: account, conversation: conversation, inbox: conversation.inbox) if customer
    create(:message, account: account, conversation: conversation, inbox: conversation.inbox, message_type: :outgoing, sender: attendant)
  end

  it 'uses the price of a typical call and the conversations of the last 7 days, up to the limit of the Curador' do
    3.times { answered }

    payload = described_class.new(account, setting).payload

    expect(payload).to include(basis: 'price', reviews_per_day: 1)
    expect(payload[:per_review_cents]).to be > 0
    expect(payload[:max_daily_cents]).to eq((payload[:per_review_cents] * 2).round(4))
    expect(payload[:monthly_cents]).to eq((payload[:per_review_cents] * 30).round(2))
  end

  it 'counts every conversation of the day when there is no limit' do
    9.times { answered }
    curator.update!(self_learning_daily_limit: nil)

    payload = described_class.new(account, setting).payload

    expect(payload).to include(reviews_per_day: 2, max_daily_cents: nil)
    expect(payload[:daily_cents]).to eq((payload[:per_review_cents] * 2).round(4))
  end

  it 'leaves out the conversations where the customer never wrote: they are not rated' do
    9.times { answered(customer: false) }

    expect(described_class.new(account, setting).payload).to include(reviews_per_day: 0, daily_cents: 0.0)
  end

  it 'uses the average cost of past audit calls when there are some' do
    stub_const("#{described_class}::MIN_HISTORY", 2)
    create(:crm_ai_usage, account: account, feature: 'daily_audit', status: 'ok', cost_cents: 0.5)
    expect(described_class.new(account, setting).payload).to include(basis: 'price') # too few to go by
    create(:crm_ai_usage, account: account, feature: 'daily_audit', status: 'ok', cost_cents: 1.5)

    expect(described_class.new(account, setting).payload).to include(basis: 'history', model: nil, per_review_cents: 1.0)
  end
end
