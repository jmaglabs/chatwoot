require 'rails_helper'

RSpec.describe AgentCapacityPolicy do
  let(:account) { create(:account) }

  it 'requires a name' do
    expect(build(:agent_capacity_policy, account: account, name: '')).not_to be_valid
  end

  it 'normalizes exclusion rules' do
    policy = create(:agent_capacity_policy, account: account,
                                            exclusion_rules: { excluded_labels: ['vip', '', 'vip'], exclude_older_than_hours: '24', foo: 1 })
    expect(policy.exclusion_rules).to eq('excluded_labels' => ['vip'], 'exclude_older_than_hours' => '24')
    expect(policy.excluded_labels).to eq(['vip'])
    expect(policy.exclude_older_than_hours).to eq(24)
  end

  it 'rejects a non-positive hour rule' do
    policy = build(:agent_capacity_policy, account: account, exclusion_rules: { exclude_older_than_hours: 0 })
    expect(policy).not_to be_valid
  end

  it 'releases agents and drops limits when destroyed' do
    policy = create(:agent_capacity_policy, account: account)
    agent = create(:user, account: account, role: :agent)
    account_user = account.account_users.find_by(user: agent)
    account_user.update!(agent_capacity_policy: policy)
    create(:inbox_capacity_limit, agent_capacity_policy: policy)

    policy.destroy!

    expect(account_user.reload.agent_capacity_policy_id).to be_nil
    expect(InboxCapacityLimit.count).to eq(0)
  end
end
