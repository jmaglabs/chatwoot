require 'rails_helper'

RSpec.describe CrmGoal do
  let(:account) { create(:account) }
  let(:seller) { create(:user, account: account, role: :agent) }

  it 'stores the first day of the month and the month label' do
    goal = create(:crm_goal, account: account, user: seller, period_start: Date.new(2026, 12, 17))

    expect(goal.period_start).to eq(Date.new(2026, 12, 1))
    expect(goal.month).to eq('2026-12')
  end

  it 'accepts only the known metrics and a positive target' do
    expect(build(:crm_goal, account: account, metric: 'commission')).not_to be_valid
    expect(build(:crm_goal, account: account, target: 0)).not_to be_valid
    expect(build(:crm_goal, account: account, metric: 'won_value', target: CrmTask::MAX_VALUE_CENTS + 1)).not_to be_valid
    expect(build(:crm_goal, account: account, metric: 'won_value', target: 5_000_000)).to be_valid
  end

  it 'allows one goal per funnel, seller, metric and month, also for the team' do
    create(:crm_goal, account: account)
    create(:crm_goal, account: account, user: seller)

    expect(build(:crm_goal, account: account)).not_to be_valid
    expect(build(:crm_goal, account: account, user: seller)).not_to be_valid
    expect(build(:crm_goal, account: account, user: seller, metric: 'won_value')).to be_valid
    expect(build(:crm_goal, account: account, period_start: Date.new(2027, 1, 1))).to be_valid
  end

  it 'enforces the uniqueness in the database too' do
    create(:crm_goal, account: account)
    duplicate = build(:crm_goal, account: account)

    expect { duplicate.save!(validate: false) }.to raise_error(ActiveRecord::RecordNotUnique)
  end

  it 'refuses a seller or a funnel from another account' do
    other = create(:account)

    expect(build(:crm_goal, account: account, user: create(:user, account: other))).not_to be_valid
    expect(build(:crm_goal, account: account, funnel: create(:crm_funnel, account: other))).not_to be_valid
  end

  it 'parses only YYYY-MM months' do
    expect(described_class.parse_month('2026-12')).to eq(Date.new(2026, 12, 1))
    expect(described_class.parse_month('2026-13')).to be_nil
    expect(described_class.parse_month('dezembro')).to be_nil
  end

  it 'goes to the account audit log' do
    goal = create(:crm_goal, account: account)

    expect(Audited::Audit.where(auditable: goal, associated: account).pluck(:action)).to eq(['create'])
  end
end
