require 'rails_helper'

RSpec.describe AutoAssignment::AssignmentService, '#perform_bulk_assignment' do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account, enable_auto_assignment: true) }
  let(:assignment_policy) { create(:assignment_policy, account: account, fair_distribution_limit: 100) }
  let(:agent_full) { create(:user, account: account, role: :agent) }
  let(:agent_free) { create(:user, account: account, role: :agent) }
  let(:policy) { create(:agent_capacity_policy, account: account) }

  before do
    account.enable_features('assignment_v2')
    account.save!
    create(:inbox_assignment_policy, inbox: inbox, assignment_policy: assignment_policy)
    [agent_full, agent_free].each { |agent| create(:inbox_member, inbox: inbox, user: agent) }
    allow(OnlineStatusTracker).to receive(:get_available_users)
      .and_return({ agent_full.id.to_s => 'online', agent_free.id.to_s => 'online' })
    account.account_users.find_by(user: agent_full).update!(agent_capacity_policy: policy)
    create(:inbox_capacity_limit, agent_capacity_policy: policy, inbox: inbox, conversation_limit: 1)
    create(:conversation, account: account, inbox: inbox, assignee: agent_full, status: :open)
  end

  it 'never assigns to an agent at the limit' do
    conversations = create_list(:conversation, 3, account: account, inbox: inbox, status: :open)
    conversations.each { |conversation| conversation.update!(assignee_id: nil) }

    described_class.new(inbox: inbox).perform_bulk_assignment(limit: 10)

    expect(conversations.map { |conversation| conversation.reload.assignee_id }).to all(eq(agent_free.id))
  end

  it 'leaves conversations unassigned when every agent is at the limit' do
    account.account_users.find_by(user: agent_free).update!(agent_capacity_policy: policy)
    create(:conversation, account: account, inbox: inbox, assignee: agent_free, status: :open)
    conversation = create(:conversation, account: account, inbox: inbox, status: :open)
    conversation.update!(assignee_id: nil)

    expect(described_class.new(inbox: inbox).perform_bulk_assignment(limit: 10)).to eq(0)
    expect(conversation.reload.assignee_id).to be_nil
  end
end
