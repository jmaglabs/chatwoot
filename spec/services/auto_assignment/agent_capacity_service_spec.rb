require 'rails_helper'

RSpec.describe AutoAssignment::AgentCapacityService do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:agent_full) { create(:user, account: account, role: :agent) }
  let(:agent_free) { create(:user, account: account, role: :agent) }
  let(:agent_no_policy) { create(:user, account: account, role: :agent) }
  let(:policy) { create(:agent_capacity_policy, account: account) }
  let(:service) { described_class.new(inbox: inbox) }

  before do
    [agent_full, agent_free, agent_no_policy].each { |agent| create(:inbox_member, inbox: inbox, user: agent) }
    account.account_users.where(user: [agent_full, agent_free]).find_each { |account_user| account_user.update!(agent_capacity_policy: policy) }
    create(:inbox_capacity_limit, agent_capacity_policy: policy, inbox: inbox, conversation_limit: 2)
    create_list(:conversation, 2, account: account, inbox: inbox, assignee: agent_full, status: :open)
    create(:conversation, account: account, inbox: inbox, assignee: agent_free, status: :open)
    create(:conversation, account: account, inbox: inbox, assignee: agent_free, status: :resolved)
  end

  it 'drops agents that reached the inbox limit and keeps the rest' do
    ids = [agent_full.id, agent_free.id, agent_no_policy.id]
    expect(service.user_ids_with_capacity(ids)).to eq([agent_free.id, agent_no_policy.id])
  end

  it 'keeps the input format for string ids' do
    expect(service.user_ids_with_capacity([agent_full.id.to_s, agent_free.id.to_s])).to eq([agent_free.id.to_s])
  end

  it 'does not limit agents in inboxes without a limit' do
    other_inbox = create(:inbox, account: account)
    other = described_class.new(inbox: other_inbox)
    expect(other.user_ids_with_capacity([agent_full.id])).to eq([agent_full.id])
  end

  it 'ignores conversations with excluded labels' do
    policy.update!(exclusion_rules: { excluded_labels: ['vip'] })
    inbox.conversations.where(assignee: agent_full).first.update!(label_list: ['vip'])
    expect(service.within_capacity?(agent_full.id)).to be(true)
  end

  it 'ignores conversations idle for longer than the hour rule' do
    policy.update!(exclusion_rules: { exclude_older_than_hours: 24 })
    inbox.conversations.where(assignee: agent_full).first.update!(last_activity_at: 3.days.ago)
    expect(service.within_capacity?(agent_full.id)).to be(true)
  end

  it 'is used by the inbox for legacy assignment' do
    expect(inbox.member_ids_with_assignment_capacity).to contain_exactly(agent_free.id, agent_no_policy.id)
  end
end
