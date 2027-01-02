require 'rails_helper'

RSpec.describe Conversations::Audience do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let!(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:teammate) { create(:user, account: account, role: :agent) }

  before { [agent, teammate].each { |user| create(:inbox_member, inbox: inbox, user: user) } }

  def systems_of(user, *systems)
    user.account_users.find_by(account: account).update!(systems: systems)
  end

  it 'has the members of the inbox and the administrators' do
    expect(described_class.new(conversation).members).to contain_exactly(agent, teammate)
    expect(described_class.tokens(conversation)).to contain_exactly(agent.pubsub_token, teammate.pubsub_token, admin.pubsub_token)
  end

  it 'leaves out the members without the Chat system (AccountSystems)' do
    systems_of(agent, 'social')
    systems_of(teammate, 'chat')

    expect(described_class.new(conversation).members).to contain_exactly(teammate)
    expect(described_class.tokens(conversation)).to contain_exactly(teammate.pubsub_token, admin.pubsub_token)
  end

  it 'looks at the systems the person has in the account of the conversation' do
    create(:account_user, account: create(:account), user: agent, systems: %w[social])

    expect(described_class.new(conversation).members).to contain_exactly(agent, teammate)
  end

  it 'leaves out who the role does not let open the conversation, but not who is in it anyway' do
    role = create(:custom_role, account: account, permissions: %w[conversation_participating_manage])
    agent.account_users.find_by(account: account).update!(custom_role: role)

    expect(described_class.new(conversation).members).to contain_exactly(teammate)
    expect(described_class.new(conversation, include_ids: [agent.id]).members).to contain_exactly(agent, teammate)
  end
end
