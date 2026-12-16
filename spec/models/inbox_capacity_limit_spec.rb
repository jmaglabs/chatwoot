require 'rails_helper'

RSpec.describe InboxCapacityLimit do
  let(:policy) { create(:agent_capacity_policy) }

  it 'requires a positive limit' do
    expect(build(:inbox_capacity_limit, agent_capacity_policy: policy, conversation_limit: 0)).not_to be_valid
  end

  it 'allows one limit per inbox in a policy' do
    limit = create(:inbox_capacity_limit, agent_capacity_policy: policy)
    duplicate = build(:inbox_capacity_limit, agent_capacity_policy: policy, inbox: limit.inbox)
    expect(duplicate).not_to be_valid
  end

  it 'rejects an inbox from another account' do
    other_inbox = create(:inbox)
    expect(build(:inbox_capacity_limit, agent_capacity_policy: policy, inbox: other_inbox)).not_to be_valid
  end
end
